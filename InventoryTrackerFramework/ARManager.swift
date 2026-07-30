//
//  ARManager.swift
//  ARiPhone
//
//  Created by Donny Weintz on 2/7/26.
//

import SwiftUI
import ARKit
import Vision
import SceneKit
import Combine


// MARK: - Configuration & Models

// struct to store configurable parameters for model inference and visuals
struct Config {
    // detection
    static let confidenceThreshold: Float = 0.90      // confidence threshold
    static let lockRadius: Float = 0.50               // 50cm exclusion zone
    static let matchRadius: Float = 0.30              // 30cm matching radius
    static let timeToLock: TimeInterval = 1.0         // Time to hold before locking
    
    // visuals
    static let boxDepth: Float = 0.2                  // 20cm deep box
    static let lineThickness: Float = 0.005           // 5mm thick lines
    static let animationDuration: TimeInterval = 0.3  // box animation duration
}

// struct to track pending objects
struct PendingObject {
    var label: String           // class label
    var position: SIMD3<Float>  // 3D position vector
    var firstSeen: Date         // timestamp of first detection
    var lastSeen: Date          // timestamp of most recent detection
    var detectionCount: Int     // how many frames this object has been seen in
}


// MARK: - Main Manager Class

class ARManager: NSObject, ObservableObject {
    // NSObject - required for ARKiut and delegates
    // ObservableObject - allows SwiftUI to observe state
    
    // public properties
    weak var sceneView: ARSCNView?       // prevent retain cycles
    let session = ARSession()            // initialize ARKit session
    @Published var isProcessing = false  // processing flag to throttle vision requests
    @Published var detectedObjects: [DetectedObject] = [] // Added by Simarleen K - 02/16
    
    // private variables
    private var requests = [VNRequest]()              // list of vision requests
    private var pendingObjects: [PendingObject] = []  // list of pending object structs
    private var lockedNodes: [SCNNode] = []           // list of confirmed objects
    
    // MARK: - Optimized Materials
    
    // create the green material to be used by the bounding boxes
    private static let neonGreenMaterial: SCNMaterial = {
        let mat = SCNMaterial()
        mat.diffuse.contents = UIColor.green
        mat.emission.contents = UIColor.green
        return mat
    }()
    
    // create the occlusion material (to block boxes obscured by real world objects)
    private static let occlusionMaterial: SCNMaterial = {
        let mat = SCNMaterial()
        mat.colorBufferWriteMask = []   // invisible
        mat.writesToDepthBuffer = true  // occludes
        mat.isDoubleSided = true
        return mat
    }()
    

    // MARK: - Initialization
    
    // constructor
    override init() {
        super.init()
        session.delegate = self
        setupVision()
    }
    
    private func setupVision() {
        // load model using helper function
        guard let visionModel = loadVisionModel() else { return }
        
        // create the Vision request - run the model and run method when completed
        let request = VNCoreMLRequest(model: visionModel, completionHandler: visionRequestCompleted)
        
        // configure and store
        request.imageCropAndScaleOption = .scaleFill
        self.requests = [request]
    }

    // helper function to load CoreML package
    private func loadVisionModel() -> VNCoreMLModel? {
        // REPLACE LATER WITH THE YOLO MODEL
        return nil
    }
}


// MARK: - Vision Processing Loop

extension ARManager: ARSessionDelegate {
    // frame update callback - called on every frame
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        // throttling: don't process if already busy
        guard !isProcessing else { return }
        isProcessing = true
        
        // get captured frame and orientation from camera
        let pixelBuffer = frame.capturedImage
        let orientation = getVisionOrientation()
        
        // run vision requests on the frame
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation)
            try? handler.perform(self.requests)
        }
    }
    
    // vision completion handler
    private func visionRequestCompleted(request: VNRequest, error: Error?) {
        // error handling
        if let error = error {
            print("Vision Error: \(error)")
            DispatchQueue.main.async { self.isProcessing = false }
            return
        }
        
        // cast results (bounding boxes, class labels, confidence scores)
        guard let results = request.results as? [VNRecognizedObjectObservation] else {
            DispatchQueue.main.async { self.isProcessing = false }
            return
        }
        
        // call processObservations method
        processObservations(results)
    }
    
    // process detected objects
    private func processObservations(_ results: [VNRecognizedObjectObservation]) {
        DispatchQueue.main.async {
            // get current time (for filtering)
            let now = Date()
            
            // clean up stale pending objects (if haven't seen in at least 0.5 seconds)
            self.pendingObjects.removeAll { now.timeIntervalSince($0.lastSeen) > 0.5 }
            
            // process new detections
            for observation in results {
                // get most confident class label
                guard let topLabel = observation.labels.first,
                      topLabel.confidence >= Config.confidenceThreshold else { continue }
                
                // get bounding box
                let bbox = observation.boundingBox
                
                // ignore partial objects at edge of screen
                if bbox.minX > 0.05 && bbox.maxX < 0.95 && bbox.minY > 0.05 && bbox.maxY < 0.95 {
                    self.performRaycastAndMatch(observation: observation, label: topLabel.identifier)
                }
            }
            
            // reset processing flag
            self.isProcessing = false
        }
    }
    
    // helper to get phone orientation
    private func getVisionOrientation() -> CGImagePropertyOrientation {
        switch UIDevice.current.orientation {
            case .portrait: return .right
            case .portraitUpsideDown: return .left
            case .landscapeLeft: return .up
            case .landscapeRight: return .down
            default: return .right
        }
    }
}


// MARK: - AR Logic (Raycasting & State Management)

extension ARManager {
    
    private func performRaycastAndMatch(observation: VNRecognizedObjectObservation, label: String) {
        guard let sceneView = self.sceneView else { return }
        
        // convert Vision bounding box (normalized 0-1) to screen points (pixels)
        let bbox = observation.boundingBox
        let screenPoint = CGPoint(
            x: bbox.midX * sceneView.bounds.width,
            y: (1 - bbox.minY) * sceneView.bounds.height
        )
        
        // use ray casting to determine horizontal plane for 3D bounding box
        guard let query = sceneView.raycastQuery(from: screenPoint, allowing: .estimatedPlane, alignment: .horizontal),
              let hitResult = sceneView.session.raycast(query).first else { return }
        
        // extract 3D position - anchor point for the 3D box
        let position = SIMD3<Float>(
            hitResult.worldTransform.columns.3.x,
            hitResult.worldTransform.columns.3.y,
            hitResult.worldTransform.columns.3.z
        )
        
        // check if there's already a locked node - prevent cluttering
        if isLocationLocked(position) { return }
        
        // update pending object logic
        updatePendingState(label: label, position: position, bbox: bbox)
    }
    
    private func isLocationLocked(_ position: SIMD3<Float>) -> Bool {
        // check if object can be placed in location (check distance to other boxes)
        for lockedNode in lockedNodes {
            let dist = simd_distance(
                SIMD3(lockedNode.simdPosition.x, 0, lockedNode.simdPosition.z),
                SIMD3(position.x, 0, position.z)
            )
            // if object is too close, don't add it to prevent cluttering environement
            if dist < Config.lockRadius { return true }
        }
        return false
    }
    
    private func updatePendingState(label: String, position: SIMD3<Float>, bbox: CGRect) {
        // check to see if another object with same class label is nearby (probably the same object)
        if let index = pendingObjects.firstIndex(where: {
            $0.label == label && simd_distance($0.position, position) < Config.matchRadius
        }) {
            // update an existing object
            var obj = pendingObjects[index]
            obj.lastSeen = Date()
            obj.position = position
            obj.detectionCount += 1
            
            // if object has been detected for long enough, lock it
            if obj.lastSeen.timeIntervalSince(obj.firstSeen) >= Config.timeToLock {
                lockObject(obj: obj, bbox: bbox)
                pendingObjects.remove(at: index)
            }
            // if object hasn't been detected for long enough, update its pending state
            else {
                pendingObjects[index] = obj
            }
        }
        else {
            // create new object
            let newObj = PendingObject(
                label: label, position: position, firstSeen: Date(),
                lastSeen: Date(), detectionCount: 1
            )
            pendingObjects.append(newObj)
        }
    }
    
    private func lockObject(obj: PendingObject, bbox: CGRect) {
        guard let sceneView = self.sceneView else { return }
        
        // calculate physical width/height based on bounding box
        let dims = calculateWorldDimensions(sceneView: sceneView, surfacePosition: obj.position, bbox: bbox)
        
        // create node
        let node = NodeFactory.createLockedNode(
            at: obj.position,
            width: dims.width,
            height: dims.height,
            label: obj.label,
            material: ARManager.neonGreenMaterial
        )
        
        // add to Scene
        sceneView.scene.rootNode.addChildNode(node)
        lockedNodes.append(node)
        
        // haptics
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        
        // animate
        node.scale = SCNVector3(0,0,0)
        node.runAction(.scale(to: 1.0, duration: Config.animationDuration))
        // Adding object - Edit by Simarleen K - 02/16
        // Notify RoomState of new detection
        let detectedObj = DetectedObject(
            className: obj.label,
            confidence: Float(Config.confidenceThreshold),
            category: categoryForLabel(obj.label),
            position: obj.position,
            timestamp: Date()
        )
        detectedObjects.append(detectedObj)
    }
    
    private func calculateWorldDimensions(sceneView: ARSCNView, surfacePosition: SIMD3<Float>, bbox: CGRect) -> (width: Float, height: Float) {
        // project the 3D surface position into screen space (x, y in pixels, z = camera depth)
        let projectedPoint = sceneView.projectPoint(SCNVector3(surfacePosition.x, surfacePosition.y, surfacePosition.z))
        
        // preserve the depth of the surface relative to the camera for consistent unprojection
        let depth = projectedPoint.z
        
        // convert normalized bounding box dimensions into pixels
        let pixelWidth = bbox.width * sceneView.bounds.width
        let pixelHeight = bbox.height * sceneView.bounds.height
    
        // screen-space point corresponding to the right edge of the bounding box at the same depth
        let screenRight = SCNVector3(projectedPoint.x + Float(pixelWidth), projectedPoint.y, depth)
        
        // screen-space point corresponding to the top edge of the bounding box at the same depth
        let screenTop = SCNVector3(projectedPoint.x, projectedPoint.y - Float(pixelHeight), depth)
        
        // unproject screen-space edge points back into world space using the camera projection
        let worldRight = sceneView.unprojectPoint(screenRight)
        let worldTop = sceneView.unprojectPoint(screenTop)
        
        // compute real world width and height based on distances at the object's depth
        let w = simd_distance(surfacePosition, SIMD3(worldRight.x, worldRight.y, worldRight.z))
        let h = simd_distance(surfacePosition, SIMD3(worldTop.x, worldTop.y, worldTop.z))
        
        return (w, h)
    }
}


// MARK: - Node Factory (Visuals)

struct NodeFactory {
    static func createLockedNode(at position: SIMD3<Float>, width: Float, height: Float, label: String, material: SCNMaterial) -> SCNNode {
        // wrapper node that represents the anchor point in world space
        let wrapperNode = SCNNode()
        wrapperNode.simdPosition = position
        
        // billboard constraint - the node rotates to face the camera
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .Y
        wrapperNode.constraints = [billboard]
        
        // wireframe box
        let boxNode = buildThickWireframe(width: width, height: height, depth: Config.boxDepth, thickness: Config.lineThickness, material: material)
        wrapperNode.addChildNode(boxNode)
        
        // text label
        let textNode = buildBoldText(label: label, height: height, material: material)
        wrapperNode.addChildNode(textNode)
        
        return wrapperNode
    }
    
    private static func buildBoldText(label: String, height: Float, material: SCNMaterial) -> SCNNode {
        // 3D text
        let textGeo = SCNText(string: label.uppercased(), extrusionDepth: 1.0)
        
        // make text bold and readable at distance
        textGeo.font = UIFont.systemFont(ofSize: 14, weight: .heavy)
        textGeo.chamferRadius = 0.1
        textGeo.materials = [material]
        
        let textNode = SCNNode(geometry: textGeo)
        
        // normalize scale
        textNode.scale = SCNVector3(0.003, 0.003, 0.003)
        
        // center text
        let (min, max) = textNode.boundingBox
        textNode.pivot = SCNMatrix4MakeTranslation((max.x - min.x) / 2, 0, 0)
        textNode.position = SCNVector3(0, height + 0.05, 0)
        
        return textNode
    }
    
    private static func buildThickWireframe(width: Float, height: Float, depth: Float, thickness: Float, material: SCNMaterial) -> SCNNode {
        // build 12 thin boxes to represent edges of 3D bounding box
        let container = SCNNode()
        let t = CGFloat(thickness)
        let w = CGFloat(width)
        let h = CGFloat(height)
        let d = CGFloat(depth)
        
        // geometry setup
        let vGeo = SCNBox(width: t, height: h, length: t, chamferRadius: 0); vGeo.materials = [material]
        let hGeo = SCNBox(width: w, height: t, length: t, chamferRadius: 0); hGeo.materials = [material]
        let dGeo = SCNBox(width: t, height: t, length: d, chamferRadius: 0); dGeo.materials = [material]
        
        let nodes = [
            // vertical
            (vGeo, SCNVector3(-w/2, h/2, -d/2)), (vGeo, SCNVector3(w/2, h/2, -d/2)),
            (vGeo, SCNVector3(-w/2, h/2, d/2)),  (vGeo, SCNVector3(w/2, h/2, d/2)),
            
            // horizontal
            (hGeo, SCNVector3(0, 0, -d/2)), (hGeo, SCNVector3(0, 0, d/2)),
            (hGeo, SCNVector3(0, h, -d/2)), (hGeo, SCNVector3(0, h, d/2)),
            
            // depth
            (dGeo, SCNVector3(-w/2, 0, 0)), (dGeo, SCNVector3(w/2, 0, 0)),
            (dGeo, SCNVector3(-w/2, h, 0)), (dGeo, SCNVector3(w/2, h, 0))
        ]
        
        for (geo, pos) in nodes {
            let n = SCNNode(geometry: geo)
            n.position = pos
            container.addChildNode(n)
        }
        
        // merge geometry into one node
        return container.flattenedClone()
    }
}


// MARK: - ARSCNViewDelegate (Occlusion Logic)

extension ARManager: ARSCNViewDelegate {
    // executes once
    func renderer(_ renderer: SCNSceneRenderer, nodeFor anchor: ARAnchor) -> SCNNode? {
        guard let meshAnchor = anchor as? ARMeshAnchor else { return nil }
        let node = SCNNode()
        
        // build occlusion geometry
        updateOcclusionNode(node, with: meshAnchor)
        return node
    }
    
    // executes every frame
    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
        guard let meshAnchor = anchor as? ARMeshAnchor else { return }
        
        // keep updates every frame
        updateOcclusionNode(node, with: meshAnchor)
    }
    
    private func updateOcclusionNode(_ node: SCNNode, with anchor: ARMeshAnchor) {
        // update Geometry
        node.geometry = SCNGeometry(arGeometry: anchor.geometry)
        
        // apply invisible occlusion material
        node.geometry?.materials = [ARManager.occlusionMaterial]
        
        // ensure green boxes are behind occulsion material
        node.renderingOrder = -100
    }
    // Categorization hardocded - edit by Simarleen K - 02/16
    // Helper: Map YOLO labels to categories
    private func categoryForLabel(_ label: String) -> String {
        let furnitureItems = ["chair", "couch", "bed", "dining table", "toilet"]
        let electronicsItems = ["laptop", "tv", "cell phone", "keyboard", "mouse", "monitor"]
        
        if furnitureItems.contains(label.lowercased()) {
            return "furniture"
        } else if electronicsItems.contains(label.lowercased()) {
            return "electronics"
        } else {
            return "other"
        }
    }
}


// MARK: - Utilities

// convert ARMeshGeometry to SCNGeometry for SceneKit rendering
extension SCNGeometry {
    // add custom initializer to SceneKit
    convenience init(arGeometry: ARMeshGeometry) {
        let vertices = arGeometry.vertices
        let normals = arGeometry.normals
        let faces = arGeometry.faces
        
        let vertexSource = SCNGeometrySource(buffer: vertices.buffer, vertexFormat: vertices.format, semantic: .vertex, vertexCount: vertices.count, dataOffset: vertices.offset, dataStride: vertices.stride)
        let normalSource = SCNGeometrySource(buffer: normals.buffer, vertexFormat: normals.format, semantic: .normal, vertexCount: normals.count, dataOffset: normals.offset, dataStride: normals.stride)
        
        let faceData = Data(bytes: faces.buffer.contents(), count: faces.buffer.length)
        let geometryElement = SCNGeometryElement(data: faceData, primitiveType: .triangles, primitiveCount: faces.count, bytesPerIndex: faces.bytesPerIndex)
        
        self.init(sources: [vertexSource, normalSource], elements: [geometryElement])
    }
}
