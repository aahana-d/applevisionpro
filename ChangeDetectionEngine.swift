import Foundation
import RealityKit
import ARKit

@MainActor
@Observable
class ChangeDetectionEngine {
    
    // Change detection results
    private(set) var displacedObjects: [DisplacedObject] = []
    private(set) var meshChanges: MeshChangeReport?
    private(set) var isAnalyzing = false
    
    // Thresholds for detection
    var displacementThreshold: Float = 0.15 // 15cm
    var meshChangeThreshold: Float = 0.10 // 10cm average vertex displacement
    
    // MARK: - Object Displacement Detection
    
    func detectDisplacedObjects(
        masterObjects: [TrackedObject],
        currentDetections: [DetectedObject]
    ) -> [DisplacedObject] {
        var displaced: [DisplacedObject] = []
        
        for masterObject in masterObjects {
            // Find the closest matching object in current scan
            let matches = currentDetections.filter { $0.category == masterObject.category }
            
            if let closestMatch = findClosestMatch(to: masterObject, in: matches) {
                let displacement = simd_distance(masterObject.position, closestMatch.position)
                
                if displacement > displacementThreshold {
                    // Object has moved significantly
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
                // Object not found at all (severe displacement or missing)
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
        return displaced
    }
    
    private func findClosestMatch(
        to target: TrackedObject,
        in candidates: [DetectedObject]
    ) -> DetectedObject? {
        guard !candidates.isEmpty else { return nil }
        
        return candidates.min { a, b in
            let distA = simd_distance(target.position, a.position)
            let distB = simd_distance(target.position, b.position)
            return distA < distB
        }
    }
    
    private func calculateSeverity(displacement: Float) -> DisplacementSeverity {
        if displacement < 0.1 {
            return .minor
        } else if displacement < 0.3 {
            return .moderate
        } else if displacement < 0.5 {
            return .major
        } else {
            return .critical
        }
    }
    
    // MARK: - Mesh Change Detection (Entropy Engine)
    
    func detectMeshChanges(
        masterMesh: MasterMeshData,
        currentMeshEntities: [UUID: ModelEntity]
    ) async -> MeshChangeReport {
        
        isAnalyzing = true
        
        // Extract current mesh vertices
        let currentVertices = extractCurrentVertices(from: currentMeshEntities)
        
        // Build spatial hash for efficient nearest-neighbor lookup
        let masterSpatialHash = buildSpatialHash(vertices: masterMesh.vertices)
        
        // Calculate vertex-by-vertex differences
        var totalDisplacement: Float = 0.0
        var displacedVertexCount = 0
        var maxDisplacement: Float = 0.0
        var changedRegions: [ChangedRegion] = []
        
        // Compare each current vertex to nearest master vertex
        for currentVertex in currentVertices {
            if let nearestMaster = findNearestVertex(
                to: currentVertex,
                in: masterSpatialHash
            ) {
                let displacement = simd_distance(currentVertex, nearestMaster.position)
                
                totalDisplacement += displacement
                
                if displacement > meshChangeThreshold {
                    displacedVertexCount += 1
                    maxDisplacement = max(maxDisplacement, displacement)
                }
            }
        }
        
        // Calculate statistics
        let averageDisplacement = currentVertices.isEmpty ? 0 : totalDisplacement / Float(currentVertices.count)
        let changePercentage = currentVertices.isEmpty ? 0 : Float(displacedVertexCount) / Float(currentVertices.count) * 100
        
        // Detect clustered changed regions
        changedRegions = detectChangedRegions(
            currentVertices: currentVertices,
            masterHash: masterSpatialHash
        )
        
        // Generate report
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
        
        print("📊 Change Detection Complete:")
        print("   Average Displacement: \(averageDisplacement * 100)cm")
        print("   Changed Vertices: \(changePercentage)%")
        print("   Max Displacement: \(maxDisplacement * 100)cm")
        
        return report
    }
    
    // MARK: - Vertex Extraction
    
    private func extractCurrentVertices(from entities: [UUID: ModelEntity]) -> [SIMD3<Float>] {
        var vertices: [SIMD3<Float>] = []
        
        for (_, entity) in entities {
            // Extract model component
            guard let modelComponent = entity.components[ModelComponent.self],
                  let mesh = modelComponent.mesh else {
                continue
            }
            
            // Get mesh descriptor
            guard let contents = mesh.contents else { continue }
            
            // Extract positions
            if let positions = contents.models.first?.parts.first?.positions {
                for position in positions {
                    // Transform to world space
                    let worldPos = entity.transform.matrix * SIMD4<Float>(position.x, position.y, position.z, 1.0)
                    vertices.append(SIMD3<Float>(worldPos.x, worldPos.y, worldPos.z))
                }
            }
        }
        
        return vertices
    }
    
    // MARK: - Spatial Hashing for Performance
    
    private func buildSpatialHash(vertices: [VertexData]) -> SpatialHash {
        let cellSize: Float = 0.1 // 10cm cells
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
    
    private func findNearestVertex(
        to position: SIMD3<Float>,
        in hash: SpatialHash
    ) -> VertexData? {
        let cellSize = hash.cellSize
        let centerCell = SIMD3<Int>(
            Int(position.x / cellSize),
            Int(position.y / cellSize),
            Int(position.z / cellSize)
        )
        
        var nearest: VertexData?
        var minDist: Float = .infinity
        
        // Check center cell and 26 neighbors
        for dx in -1...1 {
            for dy in -1...1 {
                for dz in -1...1 {
                    let cell = SIMD3<Int>(
                        centerCell.x + dx,
                        centerCell.y + dy,
                        centerCell.z + dz
                    )
                    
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
    
    // MARK: - Region Detection
    
    private func detectChangedRegions(
        currentVertices: [SIMD3<Float>],
        masterHash: SpatialHash
    ) -> [ChangedRegion] {
        var regions: [ChangedRegion] = []
        var visited = Set<Int>()
        
        // Find clusters of displaced vertices
        for (index, vertex) in currentVertices.enumerated() {
            if visited.contains(index) { continue }
            
            guard let nearest = findNearestVertex(to: vertex, in: masterHash) else {
                continue
            }
            
            let displacement = simd_distance(vertex, nearest.position)
            
            if displacement > meshChangeThreshold {
                // Start a new region
                let region = growRegion(
                    startIndex: index,
                    vertices: currentVertices,
                    masterHash: masterHash,
                    visited: &visited
                )
                
                if region.affectedVertices > 10 { // Minimum region size
                    regions.append(region)
                }
            }
        }
        
        return regions.sorted { $0.averageDisplacement > $1.averageDisplacement }
    }
    
    private func growRegion(
        startIndex: Int,
        vertices: [SIMD3<Float>],
        masterHash: SpatialHash,
        visited: inout Set<Int>
    ) -> ChangedRegion {
        var queue = [startIndex]
        var regionVertices: [SIMD3<Float>] = []
        var totalDisplacement: Float = 0
        
        while !queue.isEmpty {
            let index = queue.removeFirst()
            if visited.contains(index) { continue }
            visited.insert(index)
            
            let vertex = vertices[index]
            regionVertices.append(vertex)
            
            // Get displacement
            if let nearest = findNearestVertex(to: vertex, in: masterHash) {
                let disp = simd_distance(vertex, nearest.position)
                totalDisplacement += disp
                
                // Find nearby displaced vertices
                for (neighborIndex, neighborVertex) in vertices.enumerated() {
                    if visited.contains(neighborIndex) { continue }
                    
                    let dist = simd_distance(vertex, neighborVertex)
                    if dist < 0.2 { // 20cm proximity
                        if let neighborNearest = findNearestVertex(to: neighborVertex, in: masterHash) {
                            let neighborDisp = simd_distance(neighborVertex, neighborNearest.position)
                            if neighborDisp > meshChangeThreshold {
                                queue.append(neighborIndex)
                            }
                        }
                    }
                }
            }
        }
        
        // Calculate region center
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
        guard !vertices.isEmpty else {
            return BoundingBox3D(center: .zero, extent: .zero)
        }
        
        var min = vertices[0]
        var max = vertices[0]
        
        for vertex in vertices {
            min = SIMD3<Float>(
                Swift.min(min.x, vertex.x),
                Swift.min(min.y, vertex.y),
                Swift.min(min.z, vertex.z)
            )
            max = SIMD3<Float>(
                Swift.max(max.x, vertex.x),
                Swift.max(max.y, vertex.y),
                Swift.max(max.z, vertex.z)
            )
        }
        
        let center = (min + max) / 2
        let extent = max - min
        
        return BoundingBox3D(center: center, extent: extent)
    }
    
    private func calculateMeshSeverity(changePercentage: Float, avgDisplacement: Float) -> DisplacementSeverity {
        if changePercentage < 5 && avgDisplacement < 0.05 {
            return .minor
        } else if changePercentage < 15 && avgDisplacement < 0.15 {
            return .moderate
        } else if changePercentage < 30 && avgDisplacement < 0.30 {
            return .major
        } else {
            return .critical
        }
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
    
    var isMissing: Bool {
        currentPosition == nil
    }
}

enum DisplacementSeverity: String {
    case minor = "Minor"
    case moderate = "Moderate"
    case major = "Major"
    case critical = "Critical"
    
    var color: String {
        switch self {
        case .minor: return "green"
        case .moderate: return "yellow"
        case .major: return "orange"
        case .critical: return "red"
        }
    }
    
    var icon: String {
        switch self {
        case .minor: return "checkmark.circle"
        case .moderate: return "exclamationmark.triangle"
        case .major: return "exclamationmark.triangle.fill"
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

// MARK: - SIMD3<Int> Hashable

extension SIMD3: Hashable where Scalar == Int {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(x)
        hasher.combine(y)
        hasher.combine(z)
    }
}
