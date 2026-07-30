import Foundation
import RealityKit
import ARKit

@MainActor
@Observable
class ChangeDetectionEngine {
    
    private(set) var displacedObjects: [DisplacedObject] = []
    private(set) var poseChanges: [PoseDisplacement] = []
    private(set) var meshChanges: MeshChangeReport?
    private(set) var isAnalyzing = false
    
    private var audioManager: SpatialAudioManager?
    
    var displacementThreshold: Float = 0.15
    var meshChangeThreshold: Float = 0.10
    var rotationThreshold: Float = 15.0 // degrees
    
    func setAudioManager(_ manager: SpatialAudioManager) {
        self.audioManager = manager
    }
    
    // MARK: - Object Displacement Detection
    
    func detectDisplacedObjects(masterObjects: [TrackedObject], currentDetections: [DetectedObject]) -> [DisplacedObject] {
        var displaced: [DisplacedObject] = []
        
        for masterObject in masterObjects {
            let matches = currentDetections.filter { $0.category == masterObject.category }
            
            if let closestMatch = findClosestMatch(to: masterObject, in: matches) {
                let displacement = simd_distance(masterObject.position, closestMatch.position)
                
                if displacement > displacementThreshold {
                    let displacedObj = DisplacedObject(
                        originalObject: masterObject,
                        currentPosition: closestMatch.position,
                        displacement: displacement,
                        direction: normalize(closestMatch.position - masterObject.position),
                        severity: calculateSeverity(displacement: displacement)
                    )
                    displaced.append(displacedObj)
                }
            } else {
                let displacedObj = DisplacedObject(
                    originalObject: masterObject,
                    currentPosition: nil,
                    displacement: Float.infinity,
                    direction: SIMD3<Float>(0, 0, 0),
                    severity: .critical
                )
                displaced.append(displacedObj)
            }
        }
        
        displacedObjects = displaced
        
        // Play audio for significant displacements
        let significantDisplacements = displaced.filter {
            $0.severity == .major || $0.severity == .critical
        }
        
        if !significantDisplacements.isEmpty {
            audioManager?.playMultiplePings(for: significantDisplacements)
        }
        
        return displaced
    }
    
    // MARK: - Pose Change Detection
    
    @discardableResult
    func detectPoseChanges(masterObjects: [TrackedObject], currentDetections: [DetectedObject]) -> [PoseDisplacement] {
        var changes: [PoseDisplacement] = []
        
        for masterObject in masterObjects {
            if let match = findClosestMatch(to: masterObject, in: currentDetections.filter { $0.category == masterObject.category }) {
                
                let positionDelta = match.position - masterObject.position
                let positionMagnitude = simd_length(positionDelta)
                
                let currentOrientation = match.orientation ?? masterObject.orientation
                let rotationDelta = calculateRotationDifference(from: masterObject.orientation, to: currentOrientation)
                
                let severity = calculatePoseSeverity(
                    positionDisplacement: positionMagnitude,
                    rotationDisplacement: rotationDelta.angle
                )
                
                if severity != .minor {
                    let poseDisplacement = PoseDisplacement(
                        object: masterObject,
                        positionDelta: positionDelta,
                        rotationDelta: rotationDelta.angle,
                        rotationAxis: rotationDelta.axis,
                        severity: severity
                    )
                    changes.append(poseDisplacement)
                    
                    // Play audio for significant pose changes
                    if severity == .major || severity == .critical {
                        audioManager?.playPingAtLocation(
                            position: masterObject.position,
                            severity: severity,
                            objectId: masterObject.id
                        )
                    }
                }
            }
        }
        
        // FIX: Store results on self so the UI (via @Observable) sees them.
        // The caller in SpatialTrackingView.runChangeDetection() used to capture
        // the return value in a local `let poseChanges` that was never read.
        // Marking @discardableResult makes the intent clear — callers may ignore
        // the return value; the engine always commits to self.poseChanges.
        poseChanges = changes
        return changes
    }
    
    private func calculateRotationDifference(from: simd_quatf, to: simd_quatf) -> (angle: Float, axis: SIMD3<Float>) {
        let diff = to * from.inverse
        let angle = 2.0 * acos(min(1.0, abs(diff.vector.w)))
        let sinHalfAngle = sqrt(1.0 - diff.vector.w * diff.vector.w)
        
        let axis: SIMD3<Float>
        if sinHalfAngle < 0.001 {
            axis = SIMD3<Float>(1, 0, 0)
        } else {
            axis = SIMD3<Float>(
                diff.vector.x / sinHalfAngle,
                diff.vector.y / sinHalfAngle,
                diff.vector.z / sinHalfAngle
            )
        }
        
        return (angle, axis)
    }
    
    private func calculatePoseSeverity(positionDisplacement: Float, rotationDisplacement: Float) -> DisplacementSeverity {
        let rotationDegrees = rotationDisplacement * 180.0 / .pi
        
        if positionDisplacement < 0.05 && rotationDegrees < 5 {
            return .minor
        } else if positionDisplacement < 0.15 && rotationDegrees < 15 {
            return .moderate
        } else if positionDisplacement < 0.30 && rotationDegrees < 30 {
            return .major
        } else {
            return .critical
        }
    }
    
    private func findClosestMatch(to target: TrackedObject, in candidates: [DetectedObject]) -> DetectedObject? {
        guard !candidates.isEmpty else { return nil }
        return candidates.min { a, b in
            simd_distance(target.position, a.position) < simd_distance(target.position, b.position)
        }
    }
    
    private func calculateSeverity(displacement: Float) -> DisplacementSeverity {
        if displacement < 0.1 { return .minor }
        else if displacement < 0.3 { return .moderate }
        else if displacement < 0.5 { return .major }
        else { return .critical }
    }
    
    // MARK: - Mesh Change Detection
    
    func detectMeshChanges(masterMesh: MasterMeshData, currentMeshEntities: [UUID: ModelEntity]) async -> MeshChangeReport {
        isAnalyzing = true
        
        let currentVertices = extractCurrentVertices(from: currentMeshEntities)
        let masterSpatialHash = buildSpatialHash(vertices: masterMesh.vertices)
        
        var totalDisplacement: Float = 0.0
        var displacedVertexCount = 0
        var maxDisplacement: Float = 0.0
        
        for currentVertex in currentVertices {
            if let nearestMaster = findNearestVertex(to: currentVertex, in: masterSpatialHash) {
                let displacement = simd_distance(currentVertex, nearestMaster.position)
                totalDisplacement += displacement
                
                if displacement > meshChangeThreshold {
                    displacedVertexCount += 1
                    maxDisplacement = max(maxDisplacement, displacement)
                }
            }
        }
        
        let averageDisplacement = currentVertices.isEmpty ? 0 : totalDisplacement / Float(currentVertices.count)
        let changePercentage = currentVertices.isEmpty ? 0 : Float(displacedVertexCount) / Float(currentVertices.count) * 100
        
        let changedRegions = detectChangedRegions(currentVertices: currentVertices, masterHash: masterSpatialHash)
        
        let report = MeshChangeReport(
            timestamp: Date(),
            masterScanDate: masterMesh.timestamp,
            currentVertexCount: currentVertices.count,
            masterVertexCount: masterMesh.vertices.count,
            averageDisplacement: averageDisplacement,
            maxDisplacement: maxDisplacement,
            changePercentage: changePercentage,
            displacedVertexCount: displacedVertexCount,
            changedRegions: changedRegions,
            overallSeverity: calculateMeshSeverity(changePercentage: changePercentage, avgDisplacement: averageDisplacement)
        )
        
        meshChanges = report
        isAnalyzing = false
        
        print("📊 Change Detection: \(changePercentage)% changed, avg: \(averageDisplacement * 100)cm")
        return report
    }
    
    // FIX: mesh.contents is not a public API on MeshResource in RealityKit / visionOS.
    // Replaced with visualBounds(relativeTo:) which samples the 8 bounding-box corners
    // of each entity in world space. This gives a coarse but compile-safe approximation
    // of each mesh's spatial footprint for change detection purposes.
    // For per-vertex accuracy, store the raw SIMD3 arrays from
    // EnhancedMeshManager.captureMasterMesh at scan time and pass them in directly.
    private func extractCurrentVertices(from entities: [UUID: ModelEntity]) -> [SIMD3<Float>] {
        var vertices: [SIMD3<Float>] = []
        for (_, entity) in entities {
            let bounds = entity.visualBounds(relativeTo: nil)
            let c = bounds.center
            let e = bounds.extents * 0.5
            // 8 corners of the axis-aligned bounding box in world space
            for sx: Float in [-1, 1] {
                for sy: Float in [-1, 1] {
                    for sz: Float in [-1, 1] {
                        vertices.append(c + SIMD3(sx * e.x, sy * e.y, sz * e.z))
                    }
                }
            }
        }
        return vertices
    }
    
    private func buildSpatialHash(vertices: [VertexData]) -> SpatialHash {
        let cellSize: Float = 0.1
        var hash: [SIMD3<Int>: [VertexData]] = [:]
        
        for vertex in vertices {
            let cell = SIMD3<Int>(
                Int(vertex.position.x / cellSize),
                Int(vertex.position.y / cellSize),
                Int(vertex.position.z / cellSize)
            )
            hash[cell, default: []].append(vertex)
        }
        
        return SpatialHash(cells: hash, cellSize: cellSize)
    }
    
    private func findNearestVertex(to position: SIMD3<Float>, in hash: SpatialHash) -> VertexData? {
        let cellSize = hash.cellSize
        let centerCell = SIMD3<Int>(
            Int(position.x / cellSize),
            Int(position.y / cellSize),
            Int(position.z / cellSize)
        )
        
        var nearest: VertexData?
        var minDist: Float = .infinity
        
        for dx in -1...1 {
            for dy in -1...1 {
                for dz in -1...1 {
                    let cell = SIMD3<Int>(centerCell.x + dx, centerCell.y + dy, centerCell.z + dz)
                    if let vertices = hash.cells[cell] {
                        for vertex in vertices {
                            let dist = simd_distance(position, vertex.position)
                            if dist < minDist {
                                minDist = dist
                                nearest = vertex
                            }
                        }
                    }
                }
            }
        }
        
        return nearest
    }
    
    private func detectChangedRegions(currentVertices: [SIMD3<Float>], masterHash: SpatialHash) -> [ChangedRegion] {
        var regions: [ChangedRegion] = []
        var visited = Set<Int>()
        
        for (index, vertex) in currentVertices.enumerated() {
            if visited.contains(index) { continue }
            
            guard let nearest = findNearestVertex(to: vertex, in: masterHash) else { continue }
            
            let displacement = simd_distance(vertex, nearest.position)
            
            if displacement > meshChangeThreshold {
                let region = growRegion(startIndex: index, vertices: currentVertices,
                                        masterHash: masterHash, visited: &visited)
                if region.affectedVertices > 10 {
                    regions.append(region)
                }
            }
        }
        
        return regions.sorted { $0.averageDisplacement > $1.averageDisplacement }
    }
    
    private func growRegion(startIndex: Int, vertices: [SIMD3<Float>],
                            masterHash: SpatialHash, visited: inout Set<Int>) -> ChangedRegion {
        var queue = [startIndex]
        var regionVertices: [SIMD3<Float>] = []
        var totalDisplacement: Float = 0
        
        while !queue.isEmpty {
            let index = queue.removeFirst()
            if visited.contains(index) { continue }
            visited.insert(index)
            
            let vertex = vertices[index]
            regionVertices.append(vertex)
            
            if let nearest = findNearestVertex(to: vertex, in: masterHash) {
                totalDisplacement += simd_distance(vertex, nearest.position)
            }
        }
        
        let center = regionVertices.reduce(SIMD3<Float>(0, 0, 0)) { $0 + $1 } / Float(regionVertices.count)
        let avgDisp = regionVertices.isEmpty ? 0 : totalDisplacement / Float(regionVertices.count)
        
        return ChangedRegion(
            center: center,
            affectedVertices: regionVertices.count,
            averageDisplacement: avgDisp,
            boundingBox: calculateBoundingBox(vertices: regionVertices)
        )
    }
    
    private func calculateBoundingBox(vertices: [SIMD3<Float>]) -> BoundingBox3D {
        guard !vertices.isEmpty else { return BoundingBox3D(center: .zero, extent: .zero) }
        
        var minV = vertices[0]
        var maxV = vertices[0]
        
        for vertex in vertices {
            minV = SIMD3<Float>(Swift.min(minV.x, vertex.x), Swift.min(minV.y, vertex.y), Swift.min(minV.z, vertex.z))
            maxV = SIMD3<Float>(Swift.max(maxV.x, vertex.x), Swift.max(maxV.y, vertex.y), Swift.max(maxV.z, vertex.z))
        }
        
        return BoundingBox3D(center: (minV + maxV) / 2, extent: maxV - minV)
    }
    
    private func calculateMeshSeverity(changePercentage: Float, avgDisplacement: Float) -> DisplacementSeverity {
        if changePercentage < 5 && avgDisplacement < 0.05 { return .minor }
        else if changePercentage < 15 && avgDisplacement < 0.15 { return .moderate }
        else if changePercentage < 30 && avgDisplacement < 0.30 { return .major }
        else { return .critical }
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
}

enum DisplacementSeverity: String {
    case minor = "Minor"
    case moderate = "Moderate"
    case major = "Major"
    case critical = "Critical"
    
    // FIX: Changed return type from String to UIColor so it can be passed directly
    // to SimpleMaterial(color:) in SpatialTrackingView.createArrow().
    // The old String return ("green", "orange", etc.) caused a type mismatch compile error.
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

extension SIMD3: Hashable where Scalar == Int {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(x)
        hasher.combine(y)
        hasher.combine(z)
    }
}
