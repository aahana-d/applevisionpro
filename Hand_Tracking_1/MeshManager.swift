import SwiftUI
import RealityKit
import ARKit

@Observable
@MainActor
class MeshManager {
    private let session = ARKitSession()
    private let sceneReconstruction = SceneReconstructionProvider()
    
    let rootEntity = Entity()
    private var meshEntities: [UUID: ModelEntity] = [:]
    private var meshUpdateTask: Task<Void, Never>?
    
    var showWireframe = true
    var meshColor = UIColor.cyan.withAlphaComponent(0.5)
    var isSessionActive = false
    
    init() {
        rootEntity.name = "Room Mesh Root"
    }
    
    // MARK: - Session Management
    
    func startSession() async {
        guard SceneReconstructionProvider.isSupported else {
            print("Scene Reconstruction not supported")
            return
        }
        
        do {
            // Check permissions
            let authorizationResult = await session.requestAuthorization(for: [.worldSensing])
            if authorizationResult[.worldSensing] == .allowed {
                print("Permission Granted: Starting ARKit Session")
                try await session.run([sceneReconstruction])
                isSessionActive = true
                
                // Start processing mesh updates after session starts
                startProcessingMeshUpdates()
            } else {
                print("Permission Denied: Add NSWorldSensingUsageDescription to Info.plist")
            }
        } catch {
            print("Session Error: \(error)")
        }
    }
    
    func stopSession() {
        // Cancel the mesh update task
        meshUpdateTask?.cancel()
        meshUpdateTask = nil
        
        // Stop the ARKit session
        session.stop()
        isSessionActive = false
        print("ARKit Session Stopped")
    }
    
    func toggleSession() async {
        if isSessionActive {
            stopSession()
        } else {
            await startSession()
        }
    }
    
    // MARK: - Mesh Processing
    
    private func startProcessingMeshUpdates() {
        // Cancel any existing task
        meshUpdateTask?.cancel()
        
        // Start new mesh processing task
        meshUpdateTask = Task {
            await processMeshUpdates()
        }
    }
    
    private func processMeshUpdates() async {
        for await update in sceneReconstruction.anchorUpdates {
            // Check if task was cancelled
            if Task.isCancelled {
                print("Mesh update processing cancelled")
                break
            }
            
            let anchor = update.anchor
            
            switch update.event {
            case .added, .updated:
                updateOrCreateMesh(anchor)
            case .removed:
                if let entity = meshEntities[anchor.id] {
                    entity.removeFromParent()
                    meshEntities.removeValue(forKey: anchor.id)
                    print("Mesh Removed: \(anchor.id)")
                }
            }
        }
    }
    
    private func updateOrCreateMesh(_ anchor: MeshAnchor) {
        // Remove old mesh if it exists
        if let existingEntity = meshEntities[anchor.id] {
            existingEntity.removeFromParent()
        }
        
        // Generate Mesh Descriptor using Safe Extensions
        var meshDescriptor = MeshDescriptor()
        meshDescriptor.positions = .init(anchor.geometry.vertices.asSIMD3Array())
        meshDescriptor.primitives = .triangles(anchor.geometry.faces.asUInt32Array())
        
        // Create ModelEntity
        do {
            let meshResource = try MeshResource.generate(from: [meshDescriptor])
            
            var material = UnlitMaterial(color: meshColor)
            if showWireframe {
                material.triangleFillMode = .lines
            }
            
            let modelEntity = ModelEntity(mesh: meshResource, materials: [material])
            // Apply the anchor's transform to align with real world
            modelEntity.transform = Transform(matrix: anchor.originFromAnchorTransform)
            
            meshEntities[anchor.id] = modelEntity
            rootEntity.addChild(modelEntity)
            
            print("Mesh Updated: \(anchor.id) - Vertices: \(anchor.geometry.vertices.count), Faces: \(anchor.geometry.faces.count)")
        } catch {
            print("Failed to generate mesh for anchor \(anchor.id): \(error)")
        }
    }
    
    // MARK: - Mesh Management
    
    func deleteMesh() {
        for entity in meshEntities.values {
            entity.removeFromParent()
        }
        meshEntities.removeAll()
        print("🗑️ All mesh entities deleted - \(meshEntities.count) meshes removed")
    }
    
    func getMeshStatistics() -> (count: Int, totalVertices: Int, totalFaces: Int) {
        let count = meshEntities.count
        // These would need to be tracked if you want accurate totals
        return (count, 0, 0)
    }
}

// MARK: - GeometrySource Extension

extension GeometrySource {
    func asSIMD3Array() -> [SIMD3<Float>] {
        var result = [SIMD3<Float>]()
        result.reserveCapacity(count)
        
        let rawPointer = buffer.contents()
        for i in 0..<count {
            let byteOffset = self.offset + (i * stride)
            let val = rawPointer.advanced(by: byteOffset).assumingMemoryBound(to: SIMD3<Float>.self).pointee
            result.append(val)
        }
        return result
    }
}

// MARK: - GeometryElement Extension

extension GeometryElement {
    func asUInt32Array() -> [UInt32] {
        var result = [UInt32]()
        
        let indicesPerFace = 3
        let totalIndices = count * indicesPerFace
        result.reserveCapacity(totalIndices)
        
        let rawPointer = buffer.contents()
        
        for i in 0..<totalIndices {
            let byteOffset = i * bytesPerIndex
            let val = rawPointer.advanced(by: byteOffset).assumingMemoryBound(to: UInt32.self).pointee
            result.append(val)
        }
        return result
    }
}
