
import Foundation
import RealityKit
import ARKit
import UIKit

// MARK: - Named Object Alert  (NEW)

struct NamedObjectAlert: Identifiable {
    let id = UUID()
    let objectName: String          // e.g. "Chair", "Microscope"
    let category: ObjectCategory
    let displacement: Float         // metres
    let regionCenter: SIMD3<Float>
    let severity: DisplacementSeverity
}

// MARK: - ChangeDetectionEngine

@MainActor
@Observable
class ChangeDetectionEngine {

    private(set) var displacedObjects: [DisplacedObject]   = []
    private(set) var poseChanges: [PoseDisplacement]       = []
    private(set) var meshChanges: MeshChangeReport?        = nil
    private(set) var namedObjectAlerts: [NamedObjectAlert] = []   // NEW
    private(set) var isAnalyzing = false

    private var audioManager: SpatialAudioManager?

    // ICP engine — stateless, no @MainActor requirement.
    private let icpEngine = ICPAlignmentEngine()

    var displacementThreshold: Float = 0.15
    var meshChangeThreshold:   Float = 0.10
    var rotationThreshold:     Float = 15.0    // degrees

    func setAudioManager(_ manager: SpatialAudioManager) {
        audioManager = manager
    }

    // MARK: - Object Displacement Detection 

    @discardableResult
    func detectDisplacedObjects(masterObjects: [TrackedObject],
                                currentDetections: [DetectedObject]) -> [DisplacedObject] {
        var displaced: [DisplacedObject] = []
        for masterObject in masterObjects {
            let matches = currentDetections.filter { $0.category == masterObject.category }
            if let closest = findClosestMatch(to: masterObject, in: matches) {
                let dist = simd_distance(masterObject.position, closest.position)
                if dist > displacementThreshold {
                    displaced.append(DisplacedObject(
                        originalObject: masterObject,
                        currentPosition: closest.position,
                        displacement: dist,
                        direction: normalize(closest.position - masterObject.position),
                        severity: calculateSeverity(displacement: dist)))
                }
            } else {
                displaced.append(DisplacedObject(
                    originalObject: masterObject,
                    currentPosition: nil,
                    displacement: .infinity,
                    direction: .zero,
                    severity: .critical))
            }
        }
        displacedObjects = displaced
        let significant = displaced.filter { $0.severity == .major || $0.severity == .critical }
        if !significant.isEmpty { audioManager?.playMultiplePings(for: significant) }
        return displaced
    }

    // MARK: - Pose Change Detection 

    @discardableResult
    func detectPoseChanges(masterObjects: [TrackedObject],
                           currentDetections: [DetectedObject]) -> [PoseDisplacement] {
        var changes: [PoseDisplacement] = []
        for master in masterObjects {
            let candidates = currentDetections.filter { $0.category == master.category }
            guard let match = findClosestMatch(to: master, in: candidates) else { continue }
            let posDelta = simd_length(match.position - master.position)
            let curOri   = match.orientation ?? master.orientation
            let rotDelta = calculateRotationDifference(from: master.orientation, to: curOri)
            let sev = calculatePoseSeverity(positionDisplacement: posDelta,
                                             rotationDisplacement: rotDelta.angle)
            if sev != .minor {
                changes.append(PoseDisplacement(
                    object: master,
                    positionDelta: match.position - master.position,
                    rotationDelta: rotDelta.angle,
                    rotationAxis:  rotDelta.axis,
                    severity: sev))
                if sev == .major || sev == .critical {
                    audioManager?.playPingAtLocation(position: master.position,
                                                     severity: sev,
                                                     objectId: master.id)
                }
            }
        }
        poseChanges = changes
        return changes
    }

    // MARK: - Mesh Change Detection  (ICP + YOLO enrichment)

    /// - Parameters:
    ///   - masterMesh:    The saved master-scan data.
    ///   - currentVertices: Raw world-space vertices from the compare scan.
    ///   - yoloDetections: Optional live YOLO detections used to name displaced regions.
    @discardableResult
    func detectMeshChanges(masterMesh: MasterMeshData,
                            currentVertices: [SIMD3<Float>],
                            yoloDetections: [DetectedObject] = []) async -> MeshChangeReport {
        isAnalyzing = true
        namedObjectAlerts = []

        // ── ICP alignment (run off MainActor – heavy computation) ──────
        let alignedVertices: [SIMD3<Float>] = await Task.detached(priority: .userInitiated) {
            [weak self] in
            guard let self else { return currentVertices }

            let masterPts = masterMesh.vertices.map { $0.position }
            let result    = self.icpEngine.align(source: currentVertices, target: masterPts)

            print("""
            ICP alignment: \(result.iterations) iterations, \
            converged=\(result.converged), \
            finalError=\(String(format:"%.4f", result.finalError)) m
            """)

            // Apply the rigid transform to every compare vertex.
            let m = result.transform
            return currentVertices.map { v in
                let r = m * SIMD4<Float>(v.x, v.y, v.z, 1)
                return SIMD3<Float>(r.x, r.y, r.z)
            }
        }.value

        // ── Spatial hash of master cloud ──────────────────────────────
        let masterHash = buildSpatialHash(masterMesh.vertices)

        // ── Per-vertex diff ──────────────────────────────────────────
        var totalDisplacement:  Float = 0
        var displacedCount      = 0
        var maxDisplacement:    Float = 0

        for v in alignedVertices {
            guard let nearest = findNearestVertex(to: v, in: masterHash) else { continue }
            let d = simd_distance(v, nearest.position)
            totalDisplacement += d
            if d > meshChangeThreshold {
                displacedCount += 1
                maxDisplacement = max(maxDisplacement, d)
            }
        }

        let avg        = alignedVertices.isEmpty ? 0 : totalDisplacement / Float(alignedVertices.count)
        let changePct  = alignedVertices.isEmpty ? 0 : Float(displacedCount) / Float(alignedVertices.count) * 100
        let regions    = detectChangedRegions(currentVertices: alignedVertices, masterHash: masterHash)
        let severity   = calculateMeshSeverity(changePercentage: changePct, avgDisplacement: avg)

        let report = MeshChangeReport(
            timestamp:          Date(),
            masterScanDate:     masterMesh.timestamp,
            currentVertexCount: alignedVertices.count,
            masterVertexCount:  masterMesh.vertices.count,
            averageDisplacement: avg,
            maxDisplacement:    maxDisplacement,
            changePercentage:   changePct,
            displacedVertexCount: displacedCount,
            changedRegions:     regions,
            overallSeverity:    severity)

        meshChanges = report
        isAnalyzing = false

        // ── YOLO name enrichment ─────────────────────────────────────
        // Match each changed region centre to the nearest YOLO detection.
        if !yoloDetections.isEmpty {
            var alerts: [NamedObjectAlert] = []
            for region in regions where region.affectedVertices > 20 {
                if let match = yoloDetections.min(by: {
                    simd_distance($0.position, region.center) <
                    simd_distance($1.position, region.center)
                }), simd_distance(match.position, region.center) < 0.6 {
                    alerts.append(NamedObjectAlert(
                        objectName:  match.name.capitalized,
                        category:    match.category,
                        displacement: region.averageDisplacement,
                        regionCenter: region.center,
                        severity:    calculateMeshSeverity(
                            changePercentage: changePct,
                            avgDisplacement:  region.averageDisplacement)))
                }
            }
            // Deduplicate by name
            var seen = Set<String>()
            namedObjectAlerts = alerts.filter { seen.insert($0.objectName).inserted }
        }

        return report
    }

    // MARK: - Private helpers

    private func calculateRotationDifference(from f: simd_quatf,
                                              to t: simd_quatf) -> (angle: Float, axis: SIMD3<Float>) {
        let diff = t * f.inverse
        let angle = 2.0 * acos(min(1.0, abs(diff.vector.w)))
        let sh = sqrt(max(0, 1 - diff.vector.w * diff.vector.w))
        let axis: SIMD3<Float> = sh < 0.001
            ? SIMD3(1,0,0)
            : SIMD3(diff.vector.x/sh, diff.vector.y/sh, diff.vector.z/sh)
        return (angle, axis)
    }

    private func calculatePoseSeverity(positionDisplacement: Float,
                                        rotationDisplacement: Float) -> DisplacementSeverity {
        let deg = rotationDisplacement * 180 / .pi
        if positionDisplacement < 0.05 && deg < 5   { return .minor }
        if positionDisplacement < 0.15 && deg < 15  { return .moderate }
        if positionDisplacement < 0.30 && deg < 30  { return .major }
        return .critical
    }

    private func findClosestMatch(to target: TrackedObject,
                                   in candidates: [DetectedObject]) -> DetectedObject? {
        candidates.min { simd_distance(target.position, $0.position) <
                         simd_distance(target.position, $1.position) }
    }

    private func calculateSeverity(displacement: Float) -> DisplacementSeverity {
        if displacement < 0.1 { return .minor }
        if displacement < 0.3 { return .moderate }
        if displacement < 0.5 { return .major }
        return .critical
    }

    private func buildSpatialHash(_ vertices: [VertexData]) -> SpatialHash {
        let cellSize: Float = 0.1
        var hash: [SIMD3<Int>: [VertexData]] = [:]
        for v in vertices {
            let k = SIMD3<Int>(Int(v.position.x/cellSize),
                                Int(v.position.y/cellSize),
                                Int(v.position.z/cellSize))
            hash[k, default: []].append(v)
        }
        return SpatialHash(cells: hash, cellSize: cellSize)
    }

    private func findNearestVertex(to pos: SIMD3<Float>,
                                   in hash: SpatialHash) -> VertexData? {
        let cs = hash.cellSize
        let c  = SIMD3<Int>(Int(pos.x/cs), Int(pos.y/cs), Int(pos.z/cs))
        var best: VertexData?
        var minD: Float = .infinity
        for dx in -1...1 { for dy in -1...1 { for dz in -1...1 {
            if let pts = hash.cells[SIMD3(c.x+dx, c.y+dy, c.z+dz)] {
                for p in pts { let d = simd_distance(pos, p.position)
                    if d < minD { minD = d; best = p }
                }
            }
        }}}
        return best
    }

    private func detectChangedRegions(currentVertices: [SIMD3<Float>],
                                       masterHash: SpatialHash) -> [ChangedRegion] {
        var regions: [ChangedRegion] = []
        var visited = Set<Int>()
        for (i, v) in currentVertices.enumerated() {
            if visited.contains(i) { continue }
            guard let nearest = findNearestVertex(to: v, in: masterHash) else { continue }
            if simd_distance(v, nearest.position) > meshChangeThreshold {
                let region = growRegion(startIndex: i, vertices: currentVertices,
                                        masterHash: masterHash, visited: &visited)
                if region.affectedVertices > 10 { regions.append(region) }
            }
        }
        return regions.sorted { $0.averageDisplacement > $1.averageDisplacement }
    }

    private func growRegion(startIndex: Int, vertices: [SIMD3<Float>],
                             masterHash: SpatialHash,
                             visited: inout Set<Int>) -> ChangedRegion {
        var queue    = [startIndex]
        var pts:      [SIMD3<Float>] = []
        var totalD:   Float = 0
        while !queue.isEmpty {
            let i = queue.removeFirst()
            if visited.contains(i) { continue }
            visited.insert(i)
            let v = vertices[i]; pts.append(v)
            if let n = findNearestVertex(to: v, in: masterHash) {
                totalD += simd_distance(v, n.position)
            }
        }
        let center = pts.reduce(.zero, +) / Float(max(1, pts.count))
        let avg    = pts.isEmpty ? 0 : totalD / Float(pts.count)
        return ChangedRegion(center: center, affectedVertices: pts.count,
                              averageDisplacement: avg,
                              boundingBox: calculateBoundingBox(vertices: pts))
    }

    private func calculateBoundingBox(vertices: [SIMD3<Float>]) -> BoundingBox3D {
        guard !vertices.isEmpty else { return BoundingBox3D(center: .zero, extent: .zero) }
        var mn = vertices[0], mx = vertices[0]
        for v in vertices {
            mn = SIMD3(Swift.min(mn.x,v.x), Swift.min(mn.y,v.y), Swift.min(mn.z,v.z))
            mx = SIMD3(Swift.max(mx.x,v.x), Swift.max(mx.y,v.y), Swift.max(mx.z,v.z))
        }
        return BoundingBox3D(center: (mn+mx)/2, extent: mx-mn)
    }

    private func calculateMeshSeverity(changePercentage: Float,
                                        avgDisplacement: Float) -> DisplacementSeverity {
        if changePercentage < 5  && avgDisplacement < 0.05 { return .minor }
        if changePercentage < 15 && avgDisplacement < 0.15 { return .moderate }
        if changePercentage < 30 && avgDisplacement < 0.30 { return .major }
        return .critical
    }
}

// MARK: - Supporting Types 

struct DisplacedObject: Identifiable {
    let id = UUID()
    let originalObject: TrackedObject
    let currentPosition: SIMD3<Float>?
    let displacement: Float
    let direction: SIMD3<Float>
    let severity: DisplacementSeverity
    var isMissing: Bool { currentPosition == nil }
}

struct PoseDisplacement: Identifiable {
    let id = UUID()
    let object: TrackedObject
    let positionDelta: SIMD3<Float>
    let rotationDelta: Float
    let rotationAxis: SIMD3<Float>
    let severity: DisplacementSeverity
    var isAligned: Bool { severity == .minor }
}

enum DisplacementSeverity: String {
    case minor = "Minor", moderate = "Moderate", major = "Major", critical = "Critical"

    var uiColor: UIColor {
        switch self {
        case .minor:    return .green
        case .moderate: return .systemYellow
        case .major:    return .orange
        case .critical: return .red
        }
    }
    var icon: String {
        switch self {
        case .minor:    return "checkmark.circle"
        case .moderate: return "exclamationmark.triangle"
        case .major:    return "exclamationmark.triangle.fill"
        case .critical: return "xmark.octagon.fill"
        }
    }
}

struct MeshChangeReport: Identifiable {
    let id = UUID()
    let timestamp: Date
    let masterScanDate: Date
    let currentVertexCount: Int
    let masterVertexCount: Int
    let averageDisplacement: Float
    let maxDisplacement: Float
    let changePercentage: Float
    let displacedVertexCount: Int
    let changedRegions: [ChangedRegion]
    let overallSeverity: DisplacementSeverity
}

struct ChangedRegion: Identifiable {
    let id = UUID()
    let center: SIMD3<Float>
    let affectedVertices: Int
    let averageDisplacement: Float
    let boundingBox: BoundingBox3D
}

struct SpatialHash {
    let cells: [SIMD3<Int>: [VertexData]]
    let cellSize: Float
}
