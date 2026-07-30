import SwiftUI
import RealityKit
import ARKit

@Observable
@MainActor
class EnhancedMeshManager {
    private let session = ARKitSession()
    private let sceneReconstruction = SceneReconstructionProvider()

    let rootEntity = Entity()
    private(set) var meshEntities: [UUID: ModelEntity] = [:]
    private var meshUpdateTask: Task<Void, Never>?

    // Mesh anchors for master mesh capture
    private var meshAnchors: [UUID: MeshAnchor] = [:]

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
            let authorizationResult = await session.requestAuthorization(for: [.worldSensing])
            if authorizationResult[.worldSensing] == .allowed {
                print("Permission Granted: Starting ARKit Session")
                try await session.run([sceneReconstruction])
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
        meshUpdateTask?.cancel()

        meshUpdateTask = Task {
            await processMeshUpdates()
        }
    }

    private func processMeshUpdates() async {
        for await update in sceneReconstruction.anchorUpdates {
            if Task.isCancelled {
                print("Mesh update processing cancelled")
                break
            }

            let anchor = update.anchor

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

    // MARK: - Mesh Management

    func deleteMesh() {
        for entity in meshEntities.values {
            entity.removeFromParent()
        }
        meshEntities.removeAll()
        meshAnchors.removeAll()
        print("All mesh entities deleted")
    }

    // MARK: - Master Mesh Capture

    func captureMasterMesh(roomName: String = "Wang 2500") -> MasterMeshData {
        let startTime = Date()
        var allVertices: [VertexData] = []
        var allFaces: [FaceData] = []

        for (_, anchor) in meshAnchors {
            // Extract vertices
            let vertices = anchor.geometry.vertices.asSIMD3Array()

            let vertexData = vertices.map { position in
                VertexData(position: position, normal: nil)
            }

            allVertices.append(contentsOf: vertexData)

            // Extract faces
            let faceIndices = anchor.geometry.faces.asUInt32Array()
            for i in stride(from: 0, to: faceIndices.count, by: 3) {
                if i + 2 < faceIndices.count {
                    let face = FaceData(indices: [
                        faceIndices[i],
                        faceIndices[i + 1],
                        faceIndices[i + 2]
                    ])
                    allFaces.append(face)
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
        let count = meshEntities.count
        var totalVertices = 0
        var totalFaces = 0

        for (_, anchor) in meshAnchors {
            totalVertices += anchor.geometry.vertices.count
            totalFaces += anchor.geometry.faces.count
        }

        return (count, totalVertices, totalFaces)
    }
}

// MARK: - GeometrySource Extension

extension GeometrySource {
    func asSIMD3Array() -> [SIMD3<Float>] {
        // FIX: Added stride safety guard. SIMD3<Float> occupies 12 bytes; ARKit
        // sometimes pads stride to 16. The cast itself only reads 12 bytes so it
        // is safe, but a stride < 12 would indicate corrupted geometry data and
        // we should bail rather than produce garbage vertices.
        guard stride >= 12 else {
            print("GeometrySource: unexpected stride \(stride), skipping buffer")
            return []
        }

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
