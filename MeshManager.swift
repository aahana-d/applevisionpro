import SwiftUI
import RealityKit
import ARKit

// 3D View
struct RoomMappingView: View {
    @State private var meshManager = MeshManager()
   
    var body: some View {
        RealityView { content in
            // Add the root entity to the scene immediately
            content.add(meshManager.rootEntity)
        }
        .task {
            // Start the ARKit session when the view appears
            await meshManager.startSession()
            // Begin processing mesh updates
            await meshManager.processMeshUpdates()
        }
        .onDisappear {
            meshManager.stopSession()
        }
    }
}

// Manager Logic
@Observable
@MainActor
class MeshManager {
    private let session = ARKitSession()
    private let sceneReconstruction = SceneReconstructionProvider()
   
    let rootEntity = Entity()
    private var meshEntities: [UUID: ModelEntity] = [:]
   
    var showWireframe = true
    var meshColor = UIColor.cyan.withAlphaComponent(0.5) // Cyan for Purdue/Tech look
   
    init() {
        rootEntity.name = "Room Mesh Root"
    }
   
    func startSession() async {
        guard SceneReconstructionProvider.isSupported else {
            print("Scene Reconstruction not supported")
            // Note: Simulator DOES support it, but checks might vary.
            return
        }
       
        do { // check permissions
            let authorizationResult = await session.requestAuthorization(for: [.worldSensing])
            if authorizationResult[.worldSensing] == .allowed {
                print("Permission Granted: Starting ARKit Session")
                try await session.run([sceneReconstruction])
            } else {
                print("Permission Denied: Add NSWorldSensingUsageDescription to Info.plist")
            }
        } catch {
            print("Session Error: \(error)")
        }
    }
   
    func stopSession() {
        session.stop()
        print("ARKit Session Stopped")
    }
   
    func processMeshUpdates() async {
        for await update in sceneReconstruction.anchorUpdates { // update anchoring for points of mesh
            let anchor = update.anchor
           
            switch update.event { // update mesh as time goes on
            case .added, .updated:
                updateOrCreateMesh(anchor)
            case .removed:
                if let entity = meshEntities[anchor.id] {
                    entity.removeFromParent()
                    meshEntities.removeValue(forKey: anchor.id)
                }
            }
        }
    }

    private func updateOrCreateMesh(_ anchor: MeshAnchor) {
        // 1. Remove old mesh if it exists
        if let existingEntity = meshEntities[anchor.id] {
            existingEntity.removeFromParent()
        }
       
        // 2. Generate Mesh Descriptor using Safe Extensions
        var meshDescriptor = MeshDescriptor()
        meshDescriptor.positions = .init(anchor.geometry.vertices.asSIMD3Array())
        meshDescriptor.primitives = .triangles(anchor.geometry.faces.asUInt32Array())
       
        // 3. Create ModelEntity
        do {
            let meshResource = try MeshResource.generate(from: [meshDescriptor])
           
            var material = UnlitMaterial(color: meshColor)
            if showWireframe {
                material.triangleFillMode = .lines
            }
           
            let modelEntity = ModelEntity(mesh: meshResource, materials: [material])
            // CRITICAL: Apply the anchor's transform to align with real world
            modelEntity.transform = Transform(matrix: anchor.originFromAnchorTransform)
           
            meshEntities[anchor.id] = modelEntity
            rootEntity.addChild(modelEntity)
           
            print("Mesh Updated: \(anchor.id)")
        } catch {
            print("Failed to generate mesh: \(error)")
        }
    }
}

extension GeometrySource {
    func asSIMD3Array() -> [SIMD3<Float>] {
        var result = [SIMD3<Float>]()
        let rawPointer = buffer.contents()
        for i in 0..<count {
            // Vertex buffer logic: Offset + (Index * Stride)
            let byteOffset = offset + (i * stride)
            let val = rawPointer.advanced(by: byteOffset).assumingMemoryBound(to: SIMD3<Float>.self).pointee
            result.append(val)
        }
        return result
    }
}

extension GeometryElement {
    func asUInt32Array() -> [UInt32] {
        var result = [UInt32]()
        let rawPointer = buffer.contents()
        
        // Face buffer logic: Faces are triangles (3 indices)
        let indicesPerFace = 3
        let totalIndices = count * indicesPerFace
        
        for i in 0..<totalIndices {
            // Index buffer logic: Index * BytesPerIndex (Not Stride!)
            // We assume offset is 0 for face buffers in this context
            let byteOffset = i * bytesPerIndex
            let val = rawPointer.advanced(by: byteOffset).assumingMemoryBound(to: UInt32.self).pointee
            result.append(val)
        }
        return result
    }
}
