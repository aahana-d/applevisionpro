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
        transform.translation = position  // Where it is (X, Y, Z)
        transform.rotation = orientation  // How it's rotated (quaternion)
        
        // Create a World Anchor at this position - this persists across app sessions
        let worldAnchor = WorldAnchor(originFromAnchorTransform: transform.matrix)
        worldAnchors[objectId] = worldAnchor
        
        // Create a tracked object record with all the details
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
        
        // Add to our list of tracked objects
        trackedObjects.append(trackedObject)
        saveTrackedObjects()
        print("Saved object: \(name) at \(position)")
    }
    
    // Update an existing object's position and rotation
    func updateObject(id: UUID, newPosition: SIMD3<Float>, newOrientation: simd_quatf? = nil) async {
        
        // Find the object in our list
        guard let index = trackedObjects.firstIndex(where: { $0.id == id }) else { return }
        
        trackedObjects[index].position = newPosition
        trackedObjects[index].lastSeen = Date()
        
        // If a new orientation was provided, update that too
        if let orientation = newOrientation {
            trackedObjects[index].orientation = orientation
            var transform = trackedObjects[index].pose
            transform.rotation = orientation
            trackedObjects[index].pose = transform
        }
        
        // Create new transform with updated position/rotation
        var transform = Transform()
        transform.translation = newPosition
        transform.rotation = trackedObjects[index].orientation
        
        // Update the World Anchor to the new position
        let worldAnchor = WorldAnchor(originFromAnchorTransform: transform.matrix)
        worldAnchors[id] = worldAnchor
        
        saveTrackedObjects()
    }
    
    func removeObject(id: UUID) {
        // Remove object from list and delete its anchor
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
        // Check which tracked objects are NOT in the current detections
        trackedObjects.filter { trackedObject in
            !currentDetections.contains { detection in
                // Object found if detection is within 20cm and same category
                let distance = simd_distance(detection.position, trackedObject.position)
                return distance < 0.2 && detection.category == trackedObject.category
            }
        }
    }
    
    private func saveTrackedObjects() {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601  // Standard date format
            // Convert objects to JSON data
            let data = try encoder.encode(trackedObjects)
            try data.write(to: objectsFilePath)
            print("Saved \(trackedObjects.count) objects to disk")
        } catch {
            print("Failed to save objects: \(error)")
        }
    }
    
    private func loadTrackedObjects() {
        // Check if file exists before trying to load
        guard FileManager.default.fileExists(atPath: objectsFilePath.path) else { return }
        
        do {
            // Read file contents
            let data = try Data(contentsOf: objectsFilePath)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            // Convert JSON back to objects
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
            // Convert mesh data to JSON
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


struct TrackedObject: Codable, Identifiable {
    // Complete record of a tracked object with all its properties
    let id: UUID                    // Unique identifier
    var name: String                // Display name
    var category: ObjectCategory    // Type of object
    var position: SIMD3<Float>      // Where it is (X, Y, Z)
    var boundingBox: BoundingBox3D  // Size and shape
    var orientation: simd_quatf     // NEW: How it's rotated
    var pose: Transform             // NEW: Complete position + rotation
    var lastSeen: Date              // When we last detected it
    let anchorId: UUID              // Link to World Anchor
}

enum ObjectCategory: String, Codable, CaseIterable {
    // All the types of objects we can track
    case microscope, printer3D, oscilloscope, computer, centrifuge
    case beaker, cabinet, desk, chair, other
    
    var icon: String {
        // Return SF Symbol icon name for each category
        switch self {
        case .microscope: return "scope"
        case .printer3D: return "printer.fill"
        case .oscilloscope: return "waveform"
        case .computer: return "desktopcomputer"
        
        // LINES 191-200: More category icons
        case .centrifuge: return "rotate.3d"
        case .beaker: return "flask.fill"
        case .cabinet: return "cabinet.fill"
        case .desk: return "table.furniture.fill"
        case .chair: return "chair.fill"
        case .other: return "cube.fill"
        }
    }
}

// Simple struct for 3D bounding box (position + size)
struct BoundingBox3D: Codable {
    var center: SIMD3<Float>   // Center point
    var extent: SIMD3<Float>   // Width, height, depth
}

struct DetectedObject {
    // Object detected in real-time (not saved to disk)
    let id: UUID
    let name: String
    let category: ObjectCategory
    let position: SIMD3<Float>
    let confidence: Float           // How sure we are (0.0 to 1.0)
    let orientation: simd_quatf?    // Rotation if available
    let boundingBox3D: BoundingBox3D?  // 3D bounding box
}

struct MasterMeshData: Codable {
    
    let timestamp: Date             // When it was captured
    let vertices: [VertexData]      // All the 3D points
    let faces: [FaceData]           // How points connect (triangles)
    let metadata: MeshMetadata      // Additional info
}

// Single vertex (point) in 3D space
struct VertexData: Codable {
    let position: SIMD3<Float>      // Where the point is
    let normal: SIMD3<Float>?       // Surface direction (for lighting)
}

// Triangle face connecting three vertices
struct FaceData: Codable {
    let indices: [UInt32]           // Three vertex indices (0, 1, 2)
}

// Information about the scan
struct MeshMetadata: Codable {
    let scanDate: Date              // When captured
    let roomName: String            // Which room
    let scanDuration: TimeInterval  // How long it took
    let vertexCount: Int            // Number of points
    let faceCount: Int              // Number of triangles
}

// LINES 231-240: SIMD3 Codable
// Make SIMD3<Float> (3D vector) saveable to JSON
extension SIMD3: Codable where Scalar == Float {
    public init(from decoder: Decoder) throws {
        // Load from JSON: read three numbers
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

// Make simd_quatf (rotation quaternion) saveable to JSON
extension simd_quatf: Codable {
    public init(from decoder: Decoder) throws {
        // Load from JSON: read four numbers (x, y, z, w)
        var container = try decoder.unkeyedContainer()
        let x = try container.decode(Float.self)
        
        let y = try container.decode(Float.self)
        let z = try container.decode(Float.self)
        let w = try container.decode(Float.self)
        // Create quaternion from components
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

// Make Transform (position + rotation + scale) saveable
extension Transform: Codable {
    public init(from decoder: Decoder) throws {
        // Load all three components from JSON
        var container = try decoder.unkeyedContainer()
        let translation = try container.decode(SIMD3<Float>.self)
        let rotation = try container.decode(simd_quatf.self)
        let scale = try container.decode(SIMD3<Float>.self)
        
        // Create transform from components
        self.init()
        self.translation = translation
        self.rotation = rotation
        self.scale = scale
    }
    
    public func encode(to encoder: Encoder) throws {
        // Save all three components to JSON
        var container = encoder.unkeyedContainer()
        try container.encode(translation)
        try container.encode(rotation)
        try container.encode(scale)
    }
}

extension float4x4 {
    init(translation: SIMD3<Float>) {
        // Create identity matrix with translation
        self.init(
            SIMD4(1, 0, 0, 0),  // X axis
            SIMD4(0, 1, 0, 0),  // Y axis
            SIMD4(0, 0, 1, 0),  // Z axis
            SIMD4(translation.x, translation.y, translation.z, 1)  // Translation
        )
    }
}