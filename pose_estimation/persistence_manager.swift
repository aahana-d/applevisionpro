import ARKit
import Foundation
import RealityKit

@MainActor
@Observable
class PersistenceManager {
    // saves and loads object positions permanently to disk
    private let worldTracking = WorldTrackingProvider()
    private let session = ARKitSession()

    private(set) var trackedObjects: [TrackedObject] = []
    // Map object IDs to their World Anchors (3D positions that persist)
    private var worldAnchors: [UUID: WorldAnchor] = [:]

    private let objectsFilePath: URL
    private let masterMeshFilePath: URL

    init() {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        objectsFilePath = documentsPath.appendingPathComponent("tracked_objects.json")
        masterMeshFilePath = documentsPath.appendingPathComponent("master_mesh.json")

        // Load any previously saved objects from disk
        loadTrackedObjects()
    }

    func startTracking() async {
        guard WorldTrackingProvider.isSupported else {
            print("World tracking not supported")
            return
        }

        do {
            // Ask user for permission to access world sensing
            let authResult = await session.requestAuthorization(for: [.worldSensing])
            guard authResult[.worldSensing] == .allowed else {
                print("World sensing permission denied")
                return
            }

            try await session.run([worldTracking])
            print("World tracking started for persistence")
            // Reload all saved world anchors back into the scene
            await restoreWorldAnchors()
        } catch {
            print("Failed to start world tracking: \(error)")
        }
    }

    func stopTracking() {
        session.stop()
    }

    func saveObject(name: String, category: ObjectCategory, position: SIMD3<Float>,
                    boundingBox: BoundingBox3D, orientation: simd_quatf = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))) async {
        let objectId = UUID()

        var transform = Transform()
        transform.translation = position
        transform.rotation = orientation

        // Create a World Anchor at this position — persists across app sessions
        let worldAnchor = WorldAnchor(originFromAnchorTransform: transform.matrix)
        worldAnchors[objectId] = worldAnchor

        let trackedObject = TrackedObject(
            id: objectId,
            name: name,
            category: category,
            position: position,
            boundingBox: boundingBox,
            orientation: orientation,
            pose: transform,
            lastSeen: Date(),
            anchorId: objectId
        )

        trackedObjects.append(trackedObject)
        saveTrackedObjects()
        print("Saved object: \(name) at \(position)")
    }

    func updateObject(id: UUID, newPosition: SIMD3<Float>, newOrientation: simd_quatf? = nil) async {
        guard let index = trackedObjects.firstIndex(where: { $0.id == id }) else { return }

        trackedObjects[index].position = newPosition
        trackedObjects[index].lastSeen = Date()

        if let orientation = newOrientation {
            trackedObjects[index].orientation = orientation
            var transform = trackedObjects[index].pose
            transform.rotation = orientation
            trackedObjects[index].pose = transform
        }

        var transform = Transform()
        transform.translation = newPosition
        transform.rotation = trackedObjects[index].orientation

        let worldAnchor = WorldAnchor(originFromAnchorTransform: transform.matrix)
        worldAnchors[id] = worldAnchor

        saveTrackedObjects()
    }

    func removeObject(id: UUID) {
        trackedObjects.removeAll { $0.id == id }
        worldAnchors.removeValue(forKey: id)
        saveTrackedObjects()
    }

    func clearAllObjects() {
        trackedObjects.removeAll()
        worldAnchors.removeAll()
        saveTrackedObjects()
    }

    func findMissingObjects(currentDetections: [DetectedObject]) -> [TrackedObject] {
        trackedObjects.filter { trackedObject in
            !currentDetections.contains { detection in
                let distance = simd_distance(detection.position, trackedObject.position)
                return distance < 0.2 && detection.category == trackedObject.category
            }
        }
    }

    private func saveTrackedObjects() {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(trackedObjects)
            try data.write(to: objectsFilePath)
            print("Saved \(trackedObjects.count) objects to disk")
        } catch {
            print("Failed to save objects: \(error)")
        }
    }

    private func loadTrackedObjects() {
        guard FileManager.default.fileExists(atPath: objectsFilePath.path) else { return }

        do {
            let data = try Data(contentsOf: objectsFilePath)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            trackedObjects = try decoder.decode([TrackedObject].self, from: data)
            print("Loaded \(trackedObjects.count) tracked objects")
        } catch {
            print("Failed to load objects: \(error)")
        }
    }

    private func restoreWorldAnchors() async {
        for object in trackedObjects {
            let anchor = WorldAnchor(originFromAnchorTransform: object.pose.matrix)
            worldAnchors[object.id] = anchor
        }
        print("Restored \(worldAnchors.count) world anchors")
    }

    func saveMasterMesh(_ meshData: MasterMeshData) {
        do {
            let encoder = JSONEncoder()
            let data = try encoder.encode(meshData)
            try data.write(to: masterMeshFilePath)
            print("Saved master mesh with \(meshData.vertices.count) vertices")
        } catch {
            print("Failed to save master mesh: \(error)")
        }
    }

    func loadMasterMesh() -> MasterMeshData? {
        guard FileManager.default.fileExists(atPath: masterMeshFilePath.path) else { return nil }

        do {
            let data = try Data(contentsOf: masterMeshFilePath)
            let decoder = JSONDecoder()
            return try decoder.decode(MasterMeshData.self, from: data)
        } catch {
            print("Failed to load master mesh: \(error)")
            return nil
        }
    }

    func hasMasterMesh() -> Bool {
        FileManager.default.fileExists(atPath: masterMeshFilePath.path)
    }

    func deleteMasterMesh() {
        try? FileManager.default.removeItem(at: masterMeshFilePath)
    }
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

struct FaceData: Codable {
    let indices: [UInt32]
}

struct MeshMetadata: Codable {
    let scanDate: Date
    let roomName: String
    let scanDuration: TimeInterval
    let vertexCount: Int
    let faceCount: Int
}

// MARK: - Codable Conformances

extension SIMD3: Codable where Scalar == Float {
    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        let x = try container.decode(Float.self)
        let y = try container.decode(Float.self)
        let z = try container.decode(Float.self)
        self.init(x, y, z)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(x)
        try container.encode(y)
        try container.encode(z)
    }
}

extension simd_quatf: Codable {
    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        let x = try container.decode(Float.self)
        let y = try container.decode(Float.self)
        let z = try container.decode(Float.self)
        let w = try container.decode(Float.self)
        self.init(vector: SIMD4(x, y, z, w))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(vector.x)
        try container.encode(vector.y)
        try container.encode(vector.z)
        try container.encode(vector.w)
    }
}

extension Transform: Codable {
    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        let translation = try container.decode(SIMD3<Float>.self)
        let rotation = try container.decode(simd_quatf.self)
        let rawScale = try container.decode(SIMD3<Float>.self)

        // FIX: Guard against a persisted zero scale (e.g. from an object saved before
        // scale was tracked). A zero scale collapses the entity and produces an invalid
        // transform matrix. Default to (1,1,1) instead.
        let scale = (rawScale.x == 0 && rawScale.y == 0 && rawScale.z == 0)
            ? SIMD3<Float>(1, 1, 1)
            : rawScale

        self.init()
        self.translation = translation
        self.rotation = rotation
        self.scale = scale
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(translation)
        try container.encode(rotation)
        try container.encode(scale)
    }
}

extension float4x4 {
    init(translation: SIMD3<Float>) {
        self.init(
            SIMD4(1, 0, 0, 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(0, 0, 1, 0),
            SIMD4(translation.x, translation.y, translation.z, 1)
        )
    }
}
