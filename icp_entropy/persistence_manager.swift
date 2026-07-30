

import ARKit
import Foundation
import RealityKit

@MainActor
@Observable
class PersistenceManager {
    private var worldTracking: WorldTrackingProvider?
    private let session = ARKitSession()

    private(set) var trackedObjects: [TrackedObject] = []
    private var worldAnchors: [UUID: WorldAnchor] = [:]

    private let objectsFilePath:    URL
    private let masterMeshFilePath: URL
    private let compareMeshFilePath: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        objectsFilePath     = docs.appendingPathComponent("tracked_objects.json")
        masterMeshFilePath  = docs.appendingPathComponent("master_mesh.json")
        compareMeshFilePath = docs.appendingPathComponent("compare_mesh.json")
        loadTrackedObjects()
    }

    // MARK: - World Tracking

    func startTracking() async {
        guard WorldTrackingProvider.isSupported else { return }
        let wt = WorldTrackingProvider()
        self.worldTracking = wt
        do {
            let auth = await session.requestAuthorization(for: [.worldSensing])
            guard auth[.worldSensing] == .allowed else { return }
            try await session.run([wt])
            await restoreWorldAnchors()
        } catch { print("PersistenceManager: world tracking error \(error)") }
    }

    func stopTracking() { session.stop() }

    // MARK: - Object Management

    func saveObject(name: String, category: ObjectCategory, position: SIMD3<Float>,
                    boundingBox: BoundingBox3D,
                    orientation: simd_quatf = simd_quatf(angle: 0, axis: SIMD3(0,1,0))) async {
        let objectId = UUID()
        var transform = Transform()
        transform.translation = position
        transform.rotation    = orientation
        worldAnchors[objectId] = WorldAnchor(originFromAnchorTransform: transform.matrix)
        trackedObjects.append(TrackedObject(
            id: objectId, name: name, category: category, position: position,
            boundingBox: boundingBox, orientation: orientation, pose: transform,
            lastSeen: Date(), anchorId: objectId))
        saveTrackedObjectsAsync()
    }

    func updateObject(id: UUID, newPosition: SIMD3<Float>, newOrientation: simd_quatf? = nil) async {
        guard let idx = trackedObjects.firstIndex(where: { $0.id == id }) else { return }
        trackedObjects[idx].position = newPosition
        trackedObjects[idx].lastSeen = Date()
        if let o = newOrientation {
            trackedObjects[idx].orientation = o
            trackedObjects[idx].pose.rotation = o
        }
        var t = Transform(); t.translation = newPosition; t.rotation = trackedObjects[idx].orientation
        worldAnchors[id] = WorldAnchor(originFromAnchorTransform: t.matrix)
        saveTrackedObjectsAsync()
    }

    func removeObject(id: UUID) {
        trackedObjects.removeAll { $0.id == id }
        worldAnchors.removeValue(forKey: id)
        saveTrackedObjectsAsync()
    }

    func clearAllObjects() {
        trackedObjects.removeAll(); worldAnchors.removeAll()
        saveTrackedObjectsAsync()
    }

    func findMissingObjects(currentDetections: [DetectedObject]) -> [TrackedObject] {
        trackedObjects.filter { tracked in
            !currentDetections.contains {
                simd_distance($0.position, tracked.position) < 0.2 && $0.category == tracked.category
            }
        }
    }

    // MARK: - Persistence: Tracked Objects
    //   Encoding is done on a detached background task to avoid blocking the
    //   MainActor for large object lists.

    private func saveTrackedObjectsAsync() {
        // Capture a value-type snapshot so the background task has no MainActor dependency.
        let snapshot = trackedObjects
        let path     = objectsFilePath
        Task.detached(priority: .utility) {
            do {
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                let data = try encoder.encode(snapshot)
                try data.write(to: path, options: .atomic)
            } catch {
                print("PersistenceManager: failed to save objects — \(error)")
            }
        }
    }

    private func loadTrackedObjects() {
        guard FileManager.default.fileExists(atPath: objectsFilePath.path),
              let data = try? Data(contentsOf: objectsFilePath) else { return }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        trackedObjects = (try? decoder.decode([TrackedObject].self, from: data)) ?? []
    }

    private func restoreWorldAnchors() async {
        guard let wt = worldTracking else { return }
        for obj in trackedObjects {
            let anchor = WorldAnchor(originFromAnchorTransform: obj.pose.matrix)
            try? await wt.addAnchor(anchor)
            worldAnchors[obj.id] = anchor
        }
    }

    // MARK: - Master Mesh (slot 1 – baseline reference)
    //   encode() is O(n·vertices); run off-thread for meshes > ~20k vertices.

    func saveMasterMesh(_ mesh: MasterMeshData) {
        let path = masterMeshFilePath
        Task.detached(priority: .utility) {
            do {
                let data = try JSONEncoder().encode(mesh)
                try data.write(to: path, options: .atomic)
                print("PersistenceManager: master mesh saved (\(mesh.vertices.count) vertices)")
            } catch { print("PersistenceManager: master mesh save failed — \(error)") }
        }
    }

    func loadMasterMesh() -> MasterMeshData? {
        guard FileManager.default.fileExists(atPath: masterMeshFilePath.path),
              let data = try? Data(contentsOf: masterMeshFilePath) else { return nil }
        return try? JSONDecoder().decode(MasterMeshData.self, from: data)
    }

    /// Async variant — use from within a background Task to avoid blocking.
    func loadMasterMeshAsync() async -> MasterMeshData? {
        let path = masterMeshFilePath
        return await Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: path.path),
                  let data = try? Data(contentsOf: path) else { return nil }
            return try? JSONDecoder().decode(MasterMeshData.self, from: data)
        }.value
    }

    func hasMasterMesh() -> Bool { FileManager.default.fileExists(atPath: masterMeshFilePath.path) }
    func deleteMasterMesh() { try? FileManager.default.removeItem(at: masterMeshFilePath) }

    // MARK: - Compare Mesh (slot 2 – scan to diff against master)

    func saveCompareMesh(_ mesh: MasterMeshData) {
        let path = compareMeshFilePath
        Task.detached(priority: .utility) {
            do {
                let data = try JSONEncoder().encode(mesh)
                try data.write(to: path, options: .atomic)
                print("PersistenceManager: compare mesh saved (\(mesh.vertices.count) vertices)")
            } catch { print("PersistenceManager: compare mesh save failed — \(error)") }
        }
    }

    func loadCompareMesh() -> MasterMeshData? {
        guard FileManager.default.fileExists(atPath: compareMeshFilePath.path),
              let data = try? Data(contentsOf: compareMeshFilePath) else { return nil }
        return try? JSONDecoder().decode(MasterMeshData.self, from: data)
    }

    func loadCompareMeshAsync() async -> MasterMeshData? {
        let path = compareMeshFilePath
        return await Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: path.path),
                  let data = try? Data(contentsOf: path) else { return nil }
            return try? JSONDecoder().decode(MasterMeshData.self, from: data)
        }.value
    }

    func hasCompareMesh() -> Bool { FileManager.default.fileExists(atPath: compareMeshFilePath.path) }
    func deleteCompareMesh() { try? FileManager.default.removeItem(at: compareMeshFilePath) }
    func deleteAllMeshes() { deleteMasterMesh(); deleteCompareMesh() }
}

// MARK: - Data Models

struct TrackedObject: Codable, Identifiable {
    let id: UUID
    var name: String
    var category: ObjectCategory
    var position: SIMD3<Float>
    var boundingBox: BoundingBox3D
    var orientation: simd_quatf
    var pose: Transform
    var lastSeen: Date
    let anchorId: UUID
}

enum ObjectCategory: String, Codable, CaseIterable {
    case microscope, printer3D, oscilloscope, computer, centrifuge
    case beaker, cabinet, desk, chair, other

    var displayName: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .microscope:   return "scope"
        case .printer3D:    return "printer.fill"
        case .oscilloscope: return "waveform"
        case .computer:     return "desktopcomputer"
        case .centrifuge:   return "rotate.3d"
        case .beaker:       return "flask.fill"
        case .cabinet:      return "cabinet.fill"
        case .desk:         return "table.furniture.fill"
        case .chair:        return "chair.fill"
        case .other:        return "cube.fill"
        }
    }
}

struct BoundingBox3D: Codable {
    var center: SIMD3<Float>
    var extent: SIMD3<Float>
}

struct DetectedObject {
    let id: UUID
    let name: String
    let category: ObjectCategory
    let position: SIMD3<Float>
    let confidence: Float
    let orientation: simd_quatf?
    let boundingBox3D: BoundingBox3D?
}

struct MasterMeshData: Codable {
    let timestamp: Date
    let vertices: [VertexData]
    let faces: [FaceData]
    let metadata: MeshMetadata
}

struct VertexData: Codable {
    let position: SIMD3<Float>
    let normal: SIMD3<Float>?
}

struct FaceData: Codable { let indices: [UInt32] }

struct MeshMetadata: Codable {
    let scanDate: Date
    let roomName: String
    let scanDuration: TimeInterval
    let vertexCount: Int
    let faceCount: Int
}

extension simd_quatf: Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        self.init(vector: SIMD4(try c.decode(Float.self), try c.decode(Float.self),
                                try c.decode(Float.self), try c.decode(Float.self)))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(vector.x); try c.encode(vector.y)
        try c.encode(vector.z); try c.encode(vector.w)
    }
}

extension float4x4 {
    init(translation t: SIMD3<Float>) {
        self.init(SIMD4(1,0,0,0), SIMD4(0,1,0,0), SIMD4(0,0,1,0), SIMD4(t.x,t.y,t.z,1))
    }
}
