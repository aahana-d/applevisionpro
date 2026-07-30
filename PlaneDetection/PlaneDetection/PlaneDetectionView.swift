//
//  PlaneDetectionView.swift
//  PlaneDetection
//
//  Created by Khue Ngoc Minh Pham on 2/12/26.
//

import SwiftUI
import RealityKit
import ARKit

struct PlaneDetectionView: View {
    @State private var entityMap: [UUID: Entity] = [:]
    @State private var session = ARKitSession()
    @State private var planeProvider = PlaneDetectionProvider(alignments: [.horizontal, .vertical])

    var body: some View {
        RealityView { content in
            let root = Entity()
            content.add(root)

            Task {
                try? await session.run([planeProvider])
                for await update in planeProvider.anchorUpdates {
                    switch update.event {
                    case .added, .updated:
                        updatePlane(update.anchor, in: root)
                    case .removed:
                        removePlane(update.anchor)
                    }
                }
            }
        }
    }

    @MainActor
    func updatePlane(_ anchor: PlaneAnchor, in root: Entity) {
        if let existingEntity = entityMap[anchor.id] as? ModelEntity {
            
            // Update the mesh to match the newly sensed size/shape (not very accurate right now)
            if let newMesh = try? MeshResource.generate(from: anchor.geometry) {
                existingEntity.model?.mesh = newMesh
            }
            
            // Update the position and rotation in the world
            existingEntity.transform = Transform(matrix: anchor.originFromAnchorTransform)
            
        } else {
    
            // Generate mesh from detected geometry
            guard let mesh = try? MeshResource.generate(from: anchor.geometry) else { return }
            
            // Set colors based on classification
            let color: UIColor = {
                switch anchor.classification {
                case .table: return .red
                case .wall: return .blue
                case .floor: return .orange
                case .seat: return .green
                default: return .white
                }
            }()
            
            let material = SimpleMaterial(color: color.withAlphaComponent(0.6), isMetallic: false)
            let newEntity = ModelEntity(mesh: mesh, materials: [material])
            
            // Text Label
            let textMesh = MeshResource.generateText(
                anchor.classification.description,
                extrusionDepth: 0.001,
                font: .systemFont(ofSize: 0.04, weight: .bold)
            )
            
            let textEntity = ModelEntity(mesh: textMesh, materials: [UnlitMaterial(color: .white)])
            
            // Fix text orientation
            let flipRotation = simd_quatf(angle: .pi, axis: [0, 1, 0])
            
            if anchor.alignment == .horizontal {
                // text orientation for table
                let standUpRotation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
                textEntity.transform.rotation = flipRotation * standUpRotation
            } else {
                // text orientation for walls
                textEntity.transform.rotation = flipRotation
            }
            
            textEntity.position = [0, 0.03, 0]
            
            textEntity.components.set(BillboardComponent())
            
            newEntity.addChild(textEntity)
            
            // Add anchor's transform to the scene
            newEntity.transform = Transform(matrix: anchor.originFromAnchorTransform)
            entityMap[anchor.id] = newEntity
            root.addChild(newEntity)
        }
    }

    @MainActor
    func removePlane(_ anchor: PlaneAnchor) {
        entityMap[anchor.id]?.removeFromParent()
        entityMap.removeValue(forKey: anchor.id)
    }
}
extension MeshResource {
    static func generate(from geometry: PlaneAnchor.Geometry) throws -> MeshResource {
        var descriptor = MeshDescriptor()
        
        let vertices = geometry.meshVertices.asSIMD3(Float.self)
        descriptor.positions = MeshBuffer(vertices)
        
        let indices = geometry.meshFaces.asInt32()
        descriptor.primitives = .triangles(indices.map { UInt32($0) })
        
        return try .generate(from: [descriptor])
    }
}

// Helper to handle the raw memory buffer from ARKit
extension GeometrySource {
    func asSIMD3<T>(_ type: T.Type) -> [SIMD3<T>] {
        return (0..<count).map { i in
            buffer.contents().advanced(by: offset + (stride * i)).assumingMemoryBound(to: SIMD3<T>.self).pointee
        }
    }
}

extension GeometryElement {
    func asInt32() -> [Int32] {
        return (0..<count * bytesPerIndex / 4).map { i in
            buffer.contents().advanced(by: i * 4).assumingMemoryBound(to: Int32.self).pointee
        }
    }
}
