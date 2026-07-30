//
//  Mesh3DManager.swift
//  ObjectDetection-CoreML
//
//  Manages 3D meshes for detected objects in AR space.
//  Creates boxes/spheres with classification labels at detection locations.
//

import ARKit
import SceneKit
import simd
import CoreGraphics

/// Represents a 3D mesh for a detected object
struct Mesh3D {
    let node: SCNNode
    let detectionId: String // Unique ID based on label + position
    let label: String
    let confidence: Float
}

/// Manages 3D meshes for detected objects in AR space
final class Mesh3DManager {
    
    private let sceneView: ARSCNView
    private var meshes: [String: Mesh3D] = [:]
    private let tracker = CenteredObjectTracker()
    
    // Mesh appearance
    private let meshColor = UIColor.systemBlue.withAlphaComponent(0.6)
    private let meshEdgeColor = UIColor.systemBlue
    private let minMeshSize: Float = 0.05 // Minimum size in meters
    private let maxMeshSize: Float = 0.5  // Maximum size in meters
    
    init(sceneView: ARSCNView) {
        self.sceneView = sceneView
    }
    
    /// Update meshes based on new detections. Only creates meshes for objects
    /// that have been centered for 2+ seconds. Call from main thread.
    func updateMeshes(detections: [Detection], frame: ARFrame) {
        // Convert 2D detections to 3D world positions
        let worldMeshes = mapDetectionsTo3D(detections: detections, frame: frame)
        
        // Track centered objects and get ones ready for mesh creation
        let readyForMesh = tracker.processDetections(worldMeshes)
        
        // Only create meshes for objects that have been centered long enough
        applyMeshUpdates(readyMeshes: readyForMesh)
    }
    
    /// Map 2D detection boxes to 3D world coordinates using ARKit hit-testing
    private func mapDetectionsTo3D(detections: [Detection], frame: ARFrame) -> [(position: simd_float3, size: simd_float3, detection: Detection)] {
        var worldMeshes: [(position: simd_float3, size: simd_float3, detection: Detection)] = []
        
        let imageResolution = frame.camera.imageResolution
        
        for detection in detections {
            // Get center of detection box in image coordinates
            let centerX = detection.rect.midX * CGFloat(imageResolution.width)
            let centerY = detection.rect.midY * CGFloat(imageResolution.height)
            let centerPoint = CGPoint(x: centerX, y: centerY)
            
            // Convert to normalized image coordinates (0-1)
            let normalizedPoint = CGPoint(
                x: centerPoint.x / imageResolution.width,
                y: centerPoint.y / imageResolution.height
            )
            
            // Estimate depth from detection box size
            let boxArea = detection.rect.width * detection.rect.height
            let estimatedDepth = estimateDepthFromSize(area: Double(boxArea))
            
            // Calculate 3D size from 2D box dimensions and depth
            let boxWidth = detection.rect.width * CGFloat(imageResolution.width)
            let boxHeight = detection.rect.height * CGFloat(imageResolution.height)
            let size3D = calculate3DSize(width: boxWidth, height: boxHeight, depth: estimatedDepth, frame: frame)
            
            // Use ARKit's hit-testing to find 3D position
            let hitTestTypes: ARHitTestResult.ResultType = [.featurePoint, .estimatedHorizontalPlane, .existingPlane]
            let hitTestResults = frame.hitTest(normalizedPoint, types: hitTestTypes)
            
            if let firstResult = hitTestResults.first {
                let worldPosition = firstResult.worldTransform.columns.3
                let position = simd_float3(worldPosition.x, worldPosition.y, worldPosition.z)
                worldMeshes.append((position: position, size: size3D, detection: detection))
            } else {
                // Fallback: project center point to 3D using camera intrinsics
                if let worldPos = projectPointTo3D(
                    point: centerPoint,
                    depth: estimatedDepth,
                    frame: frame
                ) {
                    worldMeshes.append((position: worldPos, size: size3D, detection: detection))
                }
            }
        }
        
        return worldMeshes
    }
    
    /// Calculate 3D size from 2D box dimensions
    private func calculate3DSize(width: CGFloat, height: CGFloat, depth: Float, frame: ARFrame) -> simd_float3 {
        let camera = frame.camera
        let intrinsics = camera.intrinsics
        let fx = intrinsics[0][0]
        let fy = intrinsics[1][1]
        
        // Convert pixel dimensions to world dimensions at estimated depth
        let worldWidth = Float(width) * depth / fx
        let worldHeight = Float(height) * depth / fy
        let worldDepth = depth * 0.3 // Assume objects are ~30% as deep as they are wide
        
        // Clamp to reasonable bounds
        let clampedWidth = max(minMeshSize, min(maxMeshSize, worldWidth))
        let clampedHeight = max(minMeshSize, min(maxMeshSize, worldHeight))
        let clampedDepth = max(minMeshSize, min(maxMeshSize, worldDepth))
        
        return simd_float3(clampedWidth, clampedHeight, clampedDepth)
    }
    
    /// Estimate depth from detection box size (heuristic)
    private func estimateDepthFromSize(area: Double) -> Float {
        // Larger boxes = closer objects
        // This is a rough heuristic - real depth would come from LiDAR or stereo
        let normalizedArea = min(area, 0.25) // Cap at 25% of screen
        let depth = Float(2.0 - (normalizedArea * 4.0)) // 0.5m to 2.0m range
        return max(0.5, min(3.0, depth)) // Clamp between 0.5m and 3.0m
    }
    
    /// Project a 2D point to 3D using camera intrinsics
    private func projectPointTo3D(point: CGPoint, depth: Float, frame: ARFrame) -> simd_float3? {
        let camera = frame.camera
        let intrinsics = camera.intrinsics
        
        // Convert pixel coordinates to camera coordinates
        let fx = intrinsics[0][0]
        let fy = intrinsics[1][1]
        let cx = intrinsics[2][0]
        let cy = intrinsics[2][1]
        
        let x = (Float(point.x) - cx) * depth / fx
        let y = (Float(point.y) - cy) * depth / fy
        let z = -depth // Negative Z is forward in camera space
        
        // Transform from camera space to world space
        let cameraTransform = frame.camera.transform
        let cameraPosition = simd_float3(x, y, z)
        let worldPosition = simd_mul(cameraTransform, simd_float4(cameraPosition, 1.0))
        
        return simd_float3(worldPosition.x, worldPosition.y, worldPosition.z)
    }
    
    /// Apply mesh updates - only creates meshes for objects ready (centered 2+ seconds)
    private func applyMeshUpdates(readyMeshes: [(position: simd_float3, size: simd_float3, detection: Detection)]) {
        var currentMeshIds = Set<String>()
        
        for (position, size, detection) in readyMeshes {
            let meshId = "\(detection.label)_\(Int(position.x * 100))_\(Int(position.y * 100))_\(Int(position.z * 100))"
            currentMeshIds.insert(meshId)
            
            if meshes[meshId] == nil {
                // Create new mesh - this object has been centered for 2+ seconds
                let mesh = createMesh(for: detection, at: position, size: size)
                meshes[meshId] = mesh
                sceneView.scene.rootNode.addChildNode(mesh.node)
            } else {
                // Update existing mesh position and size
                if let existingMesh = meshes[meshId] {
                    existingMesh.node.simdPosition = position
                    updateMeshSize(node: existingMesh.node, size: size)
                }
            }
        }
        
        // Keep existing meshes even if they're not currently centered
        // (they persist once created)
    }
    
    /// Update mesh geometry size
    private func updateMeshSize(node: SCNNode, size: simd_float3) {
        if let box = node.geometry as? SCNBox {
            box.width = CGFloat(size.x)
            box.height = CGFloat(size.y)
            box.length = CGFloat(size.z)
            
            // Update wireframe edges too
            if let edgeNode = node.childNodes.first,
               let edgeBox = edgeNode.geometry as? SCNBox {
                edgeBox.width = CGFloat(size.x)
                edgeBox.height = CGFloat(size.y)
                edgeBox.length = CGFloat(size.z)
            }
            
            // Update label position
            if let labelNode = node.childNodes.last {
                labelNode.position = SCNVector3(0, Float(size.y / 2) + 0.05, 0)
            }
        } else if let sphere = node.geometry as? SCNSphere {
            let maxDim = max(max(size.x, size.y), size.z)
            sphere.radius = CGFloat(maxDim / 2)
            
            // Update label position
            if let labelNode = node.childNodes.last {
                labelNode.position = SCNVector3(0, Float(maxDim / 2) + 0.05, 0)
            }
        }
    }
    
    /// Create a 3D mesh node for a detection with shape-fitting dimensions
    private func createMesh(for detection: Detection, at position: simd_float3, size: simd_float3) -> Mesh3D {
        // Determine mesh shape based on object type
        let geometry: SCNGeometry
        let isRound = isRoundObject(label: detection.label)
        
        if isRound {
            // Use sphere for round objects
            let maxDim = max(max(size.x, size.y), size.z)
            let radius = CGFloat(maxDim / 2)
            geometry = SCNSphere(radius: radius)
        } else {
            // Use box for rectangular objects, matching detection dimensions
            geometry = SCNBox(
                width: CGFloat(size.x),
                height: CGFloat(size.y),
                length: CGFloat(size.z),
                chamferRadius: 0.01
            )
        }
        
        // Material
        let material = SCNMaterial()
        material.diffuse.contents = meshColor
        material.isDoubleSided = true
        geometry.materials = [material]
        
        // Create node
        let node = SCNNode(geometry: geometry)
        node.simdPosition = position
        
        // Add wireframe edges (only for boxes)
        if !isRound, let box = geometry as? SCNBox {
            let edgeGeometry = SCNBox(
                width: box.width,
                height: box.height,
                length: box.length,
                chamferRadius: 0
            )
            let edgeMaterial = SCNMaterial()
            edgeMaterial.diffuse.contents = meshEdgeColor
            edgeMaterial.fillMode = .lines
            edgeGeometry.materials = [edgeMaterial]
            let edgeNode = SCNNode(geometry: edgeGeometry)
            node.addChildNode(edgeNode)
        }
        
        // Add text label
        let labelNode = createLabelNode(for: detection)
        let labelHeight = isRound ? Float(size.y) : Float(size.y / 2)
        labelNode.position = SCNVector3(0, labelHeight + 0.05, 0)
        node.addChildNode(labelNode)
        
        let meshId = "\(detection.label)_\(Int(position.x * 100))_\(Int(position.y * 100))_\(Int(position.z * 100))"
        return Mesh3D(node: node, detectionId: meshId, label: detection.label, confidence: detection.confidence)
    }
    
    /// Create a 3D text label node
    private func createLabelNode(for detection: Detection) -> SCNNode {
        let text = "\(detection.label)\n\(Int(detection.confidence * 100))%"
        let textGeometry = SCNText(string: text, extrusionDepth: 0.01)
        textGeometry.font = UIFont.systemFont(ofSize: 0.02, weight: .bold)
        textGeometry.firstMaterial?.diffuse.contents = UIColor.white
        textGeometry.firstMaterial?.isDoubleSided = true
        
        // Center the text
        let textNode = SCNNode(geometry: textGeometry)
        let (min, max) = textGeometry.boundingBox
        textNode.pivot = SCNMatrix4MakeTranslation((max.x - min.x) / 2, (max.y - min.y) / 2, 0)
        
        // Add background plane
        let plane = SCNPlane(width: CGFloat(max.x - min.x) + 0.02, height: CGFloat(max.y - min.y) + 0.02)
        plane.firstMaterial?.diffuse.contents = UIColor.black.withAlphaComponent(0.7)
        let planeNode = SCNNode(geometry: plane)
        planeNode.position = SCNVector3((max.x + min.x) / 2, (max.y + min.y) / 2, -0.005)
        textNode.addChildNode(planeNode)
        
        // Always face camera
        let billboardConstraint = SCNBillboardConstraint()
        billboardConstraint.freeAxes = [.X, .Y]
        textNode.constraints = [billboardConstraint]
        
        return textNode
    }
    
    /// Determine if an object is round (should use sphere instead of box)
    private func isRoundObject(label: String) -> Bool {
        let roundObjects: Set<String> = [
            "ball", "sports ball", "apple", "orange", "banana", "donut",
            "bottle", "wine glass", "cup", "bowl", "clock", "vase"
        ]
        return roundObjects.contains(label.lowercased())
    }
    
    /// Clear all meshes
    func clearAllMeshes() {
        for mesh in meshes.values {
            mesh.node.removeFromParentNode()
        }
        meshes.removeAll()
    }
}
