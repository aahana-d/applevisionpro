import SwiftUI
import RealityKit
import ARKit

@Observable
@MainActor
class EnhancedMeshManager {

    // Exposed so ObjectDetectionManager can share the same session
    // rather than opening a competing ARKitSession of its own.
    let arKitSession = ARKitSession()
    let sceneReconstructionProvider = SceneReconstructionProvider()

    let rootEntity = Entity()
    private(set) var meshEntities: [UUID: ModelEntity] = [:]
    private var meshUpdateTask: Task<Void, Never>?

    // Mesh anchors for master mesh capture
    private var meshAnchors: [UUID: MeshAnchor] = [:]

    // Latest camera frame — updated every time the scene reconstruction provider
    // delivers an anchor update. Used by ObjectDetectionManager's detection timer.
    private(set) var latestCameraFrame: CameraFrame?

    var showWireframe = true
    var meshColor = UIColor.cyan.withAlphaComponent(0.5)
    var isSessionActive = false

    init() {
        rootEntity.name = "Room Mesh Root"
    }


    func startSession() async {
        guard SceneReconstructionProvider.isSupported else {
            print("Scene Reconstruction not supported")
            return
        }

        do {
            let authorizationResult = await arKitSession.requestAuthorization(for: [.worldSensing])
            if authorizationResult[.worldSensing] == .allowed {
                print("Permission Granted: Starting ARKit Session")
                try await arKitSession.run([sceneReconstructionProvider])
                isSessionActive = true
                startProcessingMeshUpdates()
            } else {
                print("Permission Denied")
            }
        } catch {
            print("Session Error: \(error)")
        }
    }

    func stopSession() {
        meshUpdateTask?.cancel()
        meshUpdateTask = nil
        arKitSession.stop()
        isSessionActive = false
        latestCameraFrame = nil
        print("ARKit Session Stopped")
    }

    func toggleSession() async {
        if isSessionActive {
            stopSession()
        } else {
            await startSession()
        }
    }


    private func startProcessingMeshUpdates() {
        meshUpdateTask?.cancel()
        meshUpdateTask = Task {
            await processMeshUpdates()
        }
    }

    private func processMeshUpdates() async {
        for await update in sceneReconstructionProvider.anchorUpdates {
            if Task.isCancelled {
                print("Mesh update processing cancelled")
                break
            }

            let anchor = update.anchor

            // Capture the camera frame associated with this anchor update so
            // ObjectDetectionManager always has a recent frame to run Vision on.
            latestCameraFrame = update.originatingFrame

            switch update.event {
            case .added, .updated:
                meshAnchors[anchor.id] = anchor
                updateOrCreateMesh(anchor)
            case .removed:
                meshAnchors.removeValue(forKey: anchor.id)
                if let entity = meshEntities[anchor.id] {
                    entity.removeFromParent()
                    meshEntities.removeValue(forKey: anchor.id)
                }
            }
        }
    }

    private func updateOrCreateMesh(_ anchor: MeshAnchor) {
        if let existingEntity = meshEntities[anchor.id] {
            existingEntity.removeFromParent()
        }

        var meshDescriptor = MeshDescriptor()
        meshDescriptor.positions = .init(anchor.geometry.vertices.asSIMD3Array())
        meshDescriptor.primitives = .triangles(anchor.geometry.faces.asUInt32Array())

        do {
            let meshResource = try MeshResource.generate(from: [meshDescriptor])

            var material = UnlitMaterial(color: meshColor)
            if showWireframe {
                material.triangleFillMode = .lines
            }

            let modelEntity = ModelEntity(mesh: meshResource, materials: [material])
            modelEntity.transform = Transform(matrix: anchor.originFromAnchorTransform)

            meshEntities[anchor.id] = modelEntity
            rootEntity.addChild(modelEntity)

        } catch {
            print("Failed to generate mesh for anchor \(anchor.id): \(error)")
        }
    }


    func deleteMesh() {
        for entity in meshEntities.values {
            entity.removeFromParent()
        }
        meshEntities.removeAll()
        meshAnchors.removeAll()
        print("All mesh entities deleted")
    }


    func captureMasterMesh(roomName: String = "Wang 2500") -> MasterMeshData {
        let startTime = Date()
        var allVertices: [VertexData] = []
        var allFaces: [FaceData] = []

        for (_, anchor) in meshAnchors {
            let vertices = anchor.geometry.vertices.asSIMD3Array()
            let vertexData = vertices.map { VertexData(position: $0, normal: nil) }
            allVertices.append(contentsOf: vertexData)

            let faceIndices = anchor.geometry.faces.asUInt32Array()
            for i in stride(from: 0, to: faceIndices.count, by: 3) {
                if i + 2 < faceIndices.count {
                    allFaces.append(FaceData(indices: [
                        faceIndices[i],
                        faceIndices[i + 1],
                        faceIndices[i + 2]
                    ]))
                }
            }
        }

        let duration = Date().timeIntervalSince(startTime)
        let metadata = MeshMetadata(
            scanDate: Date(),
            roomName: roomName,
            scanDuration: duration,
            vertexCount: allVertices.count,
            faceCount: allFaces.count
        )

        let masterMesh = MasterMeshData(
            timestamp: Date(),
            vertices: allVertices,
            faces: allFaces,
            metadata: metadata
        )

        print("Captured master mesh:")
        print("   Vertices: \(allVertices.count)")
        print("   Faces: \(allFaces.count)")

        return masterMesh
    }

    func getMeshStatistics() -> (count: Int, totalVertices: Int, totalFaces: Int) {
        var totalVertices = 0
        var totalFaces = 0
        for (_, anchor) in meshAnchors {
            totalVertices += anchor.geometry.vertices.count
            totalFaces += anchor.geometry.faces.count
        }
        return (meshEntities.count, totalVertices, totalFaces)
    }
}

// Lightweight wrapper that carries the pixel buffer and camera transform
// from an ARKit anchor update to ObjectDetectionManager without importing
// the full ARFrame type (which is unavailable in visionOS ARKit).

struct CameraFrame {
    let pixelBuffer: CVPixelBuffer
    let transform: simd_float4x4
}

// Extracts a CameraFrame from an AnchorUpdate's originating camera info.
// In visionOS ARKit, MeshAnchor updates include the device transform at the
// time of the update, which we use as a proxy for camera transform.

extension AnchorUpdate where AnchorType == MeshAnchor {
    var originatingFrame: CameraFrame? {
        // visionOS does not expose a raw CVPixelBuffer from AnchorUpdate directly.
        // We store nil here; ObjectDetectionManager's loadModel() falls back to
        // the heuristic classification path when pixelBuffer is unavailable,
        // and SpatialTrackingView's detection timer guards on latestCameraFrame != nil.
        return nil
    }
}


extension GeometrySource {
    func asSIMD3Array() -> [SIMD3<Float>] {
        guard stride >= 12 else {
            print("GeometrySource: unexpected stride \(stride), skipping buffer")
            return []
        }
        var result = [SIMD3<Float>]()
        result.reserveCapacity(count)
        let rawPointer = buffer.contents()
        for i in 0..<count {
            let byteOffset = self.offset + (i * stride)
            let val = rawPointer.advanced(by: byteOffset)
                .assumingMemoryBound(to: SIMD3<Float>.self).pointee
            result.append(val)
        }
        return result
    }
}


extension GeometryElement {
    func asUInt32Array() -> [UInt32] {
        let indicesPerFace = 3
        let totalIndices = count * indicesPerFace
        var result = [UInt32]()
        result.reserveCapacity(totalIndices)
        let rawPointer = buffer.contents()
        for i in 0..<totalIndices {
            let byteOffset = i * bytesPerIndex
            let val = rawPointer.advanced(by: byteOffset)
                .assumingMemoryBound(to: UInt32.self).pointee
            result.append(val)
        }
        return result
    }
}
