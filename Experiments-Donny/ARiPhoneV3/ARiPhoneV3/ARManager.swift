//
//  ARManager.swift
//  ARiPhoneV3
//
//  Created by Donny Weintz on 2/15/26.
//
//  Acknowledgement: Portions of this app's code were generated and debugged with the assistance
//  of Xcode's built in AI assistant and Google Gemini.
//
//  This file is responsible for the logic and state updates that occur throughout the
//  app's runtime, including querying the YOLOv8 model, keeping track of objects, updating
//  object state, and rendering bounding boxes in the 3D environment. To see more details/diagrams
//  on app logic and flow, see Week 4, Week 5, and Week 6 presentations, as well as my notebook.
//
//  This is Version3 of the app and it builds off code from Weeks 4 and 5. The primary changes
//  include improved depth estimation using a grid sampling of ray casts and orientation estimation
//  using mesh surface normals. Other changes include limiting detection distance, setting a max
//  number of detections, and averaging attributes in the Pending Object State. These changes
//  improve the accuracy of bounding box placements and prevent cluttering the 3D space.

import SwiftUI
import ARKit
import Vision
import SceneKit
import Combine


// MARK: - Configuration & Models

// struct to store configurable parameters for model inference and visuals
struct Config {
    // detection
    static let confidenceThreshold: Float = 0.85      // confidence threshold
    static let lockRadius: Float = 0.50               // 50cm exclusion zone
    static let matchRadius: Float = 0.40              // 40cm matching radius
    static let timeToLock: TimeInterval = 0.8         // time to hold before locking
    static let maxObjects: Int = 50                   // maximum number of detections allowed
    static let cooldown: TimeInterval = 1.5           // cooldown time after locking
    static let maxDetectionDistance: Float = 1.5      // max distance from camera where objects can be detected
    static let gapThreshold: Float = 0.50             // gap between object and background
    
    // visuals
    static let lineThickness: Float = 0.006           // 6mm bounding box line thickness
    static let defaultDepth: Float = 0.15             // 15cm default box depth
    static let boxFontSize: CGFloat = 14              // font size for text labels on boxes
    static let animationDuration: TimeInterval = 0.4  // box animation duration
}

// struct to track pending objects
struct PendingObject {
    var label: String           // class label
    var position: SIMD3<Float>  // 3D position vector
    var firstSeen: Date         // timestamp of first detection
    var lastSeen: Date          // timestamp of most recent detection
    var bounds: SIMD3<Float>    // object dimensions at world scale
    var rotation: simd_float4   // object orientation
}


// MARK: - Main Manager Class

class ARManager: NSObject, ObservableObject {
    // NSObject - required for ARKiut and delegates
    // ObservableObject - allows SwiftUI to observe state
    
    // public properties
    weak var sceneView: ARSCNView?                     // prevent retain cycles
    let session = ARSession()                          // initialize ARKit session
    @Published var isProcessing = false                // processing flag to throttle vision requests
    private var lastLockTime: Date = Date.distantPast  // initialize last last lock time
    
    // private variables
    private var requests = [VNRequest]()               // list of vision requests
    private var pendingObjects: [PendingObject] = []   // list of pending object structs
    private var lockedNodes: [SCNNode] = []            // list of confirmed objects
    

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
        do {
            let config = MLModelConfiguration()
            
            // try to load CoreML package (yolov8n)
            let mlModel = try yolov8n(configuration: config).model
            return try VNCoreMLModel(for: mlModel)
        } catch {
            print("Failed to load CoreML model: \(error.localizedDescription)")
            return nil
        }
    }
}


// MARK: - Vision Processing Loop

extension ARManager: ARSessionDelegate {
    // frame update callback - called on every frame
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        // lock cooldown
        if Date().timeIntervalSince(lastLockTime) < Config.cooldown { return }
        
        // throttling: don't process if already busy
        guard !isProcessing, lockedNodes.count < Config.maxObjects else { return }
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
                    self.performDenseAnalysis(observation: observation, label: topLabel.identifier)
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
    
    private func performDenseAnalysis(observation: VNRecognizedObjectObservation, label: String) {
        guard let sceneView = self.sceneView else { return }
        guard let currentFrame = session.currentFrame else { return }
        
        // extract bounding box
        let bbox = observation.boundingBox
        
        // initialize empty lists to stores positions and normals
        var hits: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        
        // perform grid sampling
        let steps = [0.2, 0.35, 0.5, 0.65, 0.8]
        
        // get camera position
        let cameraPos = SIMD3<Float>(currentFrame.camera.transform.columns.3.x,
                                     currentFrame.camera.transform.columns.3.y,
                                     currentFrame.camera.transform.columns.3.z)
        
        // convert detection to screen pixel for each grid point
        for xStep in steps {
            for yStep in steps {
                let x = bbox.minX + (bbox.width * xStep)
                let y = 1.0 - (bbox.minY + (bbox.height * yStep))
                let screenPoint = CGPoint(x: x * sceneView.bounds.width, y: y * sceneView.bounds.height)
                
                // perform ray cast into the mesh
                let options: [SCNHitTestOption: Any] = [.searchMode: SCNHitTestSearchMode.closest.rawValue]
                if let hit = sceneView.hitTest(screenPoint, options: options).first(where: {
                    sceneView.anchor(for: $0.node) is ARMeshAnchor
                }) {
                    // collect world coordinates of each ray cast hit
                    hits.append(SIMD3<Float>(hit.worldCoordinates))
                    
                    // collect suface normals (direction) of each ray cast hit
                    normals.append(SIMD3<Float>(hit.worldNormal))
                }
            }
        }
        
        if hits.count < 3 { return }
        
        // filter ray casts
        var hitData: [(pos: SIMD3<Float>, norm: SIMD3<Float>, dist: Float)] = []
        
        // combine each hit position with its normal and compute distance from camera
        for i in 0..<hits.count {
            let position = hits[i]
            let normal   = normals[i]
            let distance = simd_distance(cameraPos, position)
            
            hitData.append((pos: position, norm: normal, dist: distance))
        }

        // sort points so the closest points to the camera come first
        hitData.sort { a, b in
            return a.dist < b.dist
        }
        
        // return if closest point is larger than max detection distance
        guard let closestPoint = hitData.first else { return }
        if closestPoint.dist > Config.maxDetectionDistance { return }
        
        // gap analysis - check if major distance between 2 points in sorted list
        var cutIndex = hitData.count
        for i in 1..<hitData.count {
            let jump = hitData[i].dist - hitData[i-1].dist
            if jump > Config.gapThreshold {
                cutIndex = i
                break
            }
        }
        
        // trim list
        hitData = Array(hitData.prefix(cutIndex))
        
        if hitData.isEmpty { return }
        
        // calculate center and normal
        var minB = SIMD3<Float>(1000, 1000, 1000)     // temp value (smallest x, y, z)
        var maxB = SIMD3<Float>(-1000, -1000, -1000)  // temp value (largest x, y, z)
        var avgNormal = SIMD3<Float>(0, 0, 0)
        
        // loop over every hit
        for hit in hitData {
            minB = min(minB, hit.pos)
            maxB = max(maxB, hit.pos)
            avgNormal += hit.norm
        }
        
        // calculate geometric center of the mesh hits
        let hitCenter = (minB + maxB) / 2
        
        // get average normal (direction of object)
        avgNormal = simd_normalize(avgNormal / Float(hitData.count))
        
        // calculate bounding 3D box dimensions
        
        // get the depth of the object relative to the camera
        let projectedCenter = sceneView.projectPoint(SCNVector3(hitCenter))
        let zDepth = projectedCenter.z
        
        // convert YOLO normalized coordinates to screen pixels
        let screenMinX = Float(bbox.minX * sceneView.bounds.width)
        let screenMaxX = Float(bbox.maxX * sceneView.bounds.width)
        let screenMinY = Float((1 - bbox.maxY) * sceneView.bounds.height)
        let screenMaxY = Float((1 - bbox.minY) * sceneView.bounds.height)
        
        // unproject the 2D corners into 3D space at the object's Z-depth
        let bl = sceneView.unprojectPoint(SCNVector3(screenMinX, screenMaxY, zDepth))  // bottom-left
        let tr = sceneView.unprojectPoint(SCNVector3(screenMaxX, screenMinY, zDepth))  // top-right
        let br = sceneView.unprojectPoint(SCNVector3(screenMaxX, screenMaxY, zDepth))  // bottom-right
        
        // calculate width and height from these 3D points
        let width = simd_distance(SIMD3<Float>(bl), SIMD3<Float>(br))
        let height = simd_distance(SIMD3<Float>(tr), SIMD3<Float>(br))
        
        // calculate depth using min and max distance from camera
        let minDistance = hitData.first?.dist ?? 0
        let maxDistance = hitData.last?.dist ?? 0
        let depth = maxDistance - minDistance
        
        // create bounding box dimensions (width, height, and depth)
        let bounds = SIMD3<Float>(width, height, depth)
        
        // calculate rotation - flatten average normal to horizontal plane
        let flatNormal = simd_normalize(SIMD3<Float>(avgNormal.x, 0, avgNormal.z))
        
        // determine rotation angle
        let rotationAngle = atan2(flatNormal.x, flatNormal.z)
        
        // define quaternion
        let rotation = simd_quatf(angle: rotationAngle, axis: SIMD3<Float>(0, 1, 0)).vector
               
        // update state
        if isDuplicate(position: hitCenter) { return }
        
        // update the pending state
        updatePendingState(
            label: label,
            position: hitCenter,
            bounds: bounds,
            rotation: rotation
        )
    }
    
    private func isDuplicate(position: SIMD3<Float>) -> Bool {
        // check if object can be placed in location (check distance to other boxes)
        for node in lockedNodes {
            if simd_distance(node.simdPosition, position) < Config.lockRadius { return true }
        }
        return false
    }
    
    private func updatePendingState(label: String, position: SIMD3<Float>, bounds: SIMD3<Float>, rotation: simd_float4) {
        // check to see if another object with same class label is nearby (probably the same object)
        if let index = pendingObjects.firstIndex(where: {
            $0.label == label && simd_distance($0.position, position) < Config.matchRadius
        }) {
            // update an existing object
            var obj = pendingObjects[index]
            
            // update time last seen
            obj.lastSeen = Date()
            
            // update position
            let alpha: Float = 0.2
            obj.position = simd_mix(obj.position, position, SIMD3<Float>(repeating: alpha))
            
            // update bounds
            obj.bounds = simd_mix(obj.bounds, bounds, SIMD3<Float>(repeating: alpha))
            
            // update rotation
            let oldQuat = simd_quatf(vector: obj.rotation)
            let newQuat = simd_quatf(vector: rotation)
            let smoothed = simd_slerp(oldQuat, newQuat, 0.2)
            obj.rotation = smoothed.vector

            // if object has been detected for long enough, lock it
            if obj.lastSeen.timeIntervalSince(obj.firstSeen) >= Config.timeToLock {
                lockObject(obj: obj)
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
                label: label, position: position, firstSeen: Date(), lastSeen: Date(),
                bounds: bounds, rotation: rotation,
            )
            pendingObjects.append(newObj)
        }
    }
    
    private func lockObject(obj: PendingObject) {
        guard let sceneView = self.sceneView else { return }
        lastLockTime = Date()
        
        // create node
        let node = NodeFactory.createBox(
            bounds: obj.bounds,
            rotation: obj.rotation,
            label: obj.label,
            material: ARManager.neonGreenMaterial
        )
        node.simdPosition = obj.position
        
        // add to the scene
        sceneView.scene.rootNode.addChildNode(node)
        lockedNodes.append(node)
        
        // haptics
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        
        // animate
        node.scale = SCNVector3(0,0,0)
        node.runAction(.scale(to: 1.0, duration: Config.animationDuration))
    }
}


// MARK: - Node Facotry (Visuals)

struct NodeFactory {
    static func createBox(bounds: SIMD3<Float>, rotation: simd_float4, label: String, material: SCNMaterial) -> SCNNode {
        // wrapper node that represents the anchor point in world space
        let wrapper = SCNNode()
        
        // create wireframe
        let w = CGFloat(bounds.x)
        let h = CGFloat(bounds.y)
        let d = CGFloat(bounds.z)
        let t = CGFloat(Config.lineThickness)
        
        // create edges
        let edges = buildEdges(w: w, h: h, d: d, t: t, mat: material)
        wrapper.addChildNode(edges)
        
        // create 3D text label
        let textGeo = SCNText(string: label.uppercased(), extrusionDepth: 0.0)
        textGeo.font = UIFont.systemFont(ofSize: Config.boxFontSize, weight: .bold)
        textGeo.firstMaterial?.diffuse.contents = UIColor.green
        textGeo.firstMaterial?.isDoubleSided = true
        
        let textNode = SCNNode(geometry: textGeo)
        
        // normalize scale
        textNode.scale = SCNVector3(0.003, 0.003, 0.003)
        
        // center text
        let (min, max) = textNode.boundingBox
        textNode.pivot = SCNMatrix4MakeTranslation((max.x - min.x)/2, min.y, 0)
        
        // position on top
        textNode.position = SCNVector3(0, h/2 + 0.02, 0)
        
        // billboard constraint for text only
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .Y
        textNode.constraints = [billboard]
        
        wrapper.addChildNode(textNode)
        
        // apply rotation to entire wrapper (yaw aligned)
        wrapper.simdOrientation = simd_quatf(vector: rotation)
        
        return wrapper
    }
    
    static func buildEdges(w: CGFloat, h: CGFloat, d: CGFloat, t: CGFloat, mat: SCNMaterial) -> SCNNode {
        let root = SCNNode()
        
        // helper
        func addBar(_ width: CGFloat, _ height: CGFloat, _ length: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) {
            let box = SCNBox(width: width, height: height, length: length, chamferRadius: 0)
            box.materials = [mat]
            let node = SCNNode(geometry: box)
            node.position = SCNVector3(x, y, z)
            root.addChildNode(node)
        }
        
        // dimensions
        let hw = w/2; let hh = h/2; let hd = d/2
        
        // verticals
        addBar(t, h, t, -hw, 0, -hd)
        addBar(t, h, t, hw, 0, -hd)
        addBar(t, h, t, -hw, 0, hd)
        addBar(t, h, t, hw, 0, hd)
        
        // top/bottom horizontals
        addBar(w, t, t, 0, -hh, -hd); addBar(w, t, t, 0, hh, -hd)
        addBar(w, t, t, 0, -hh, hd);  addBar(w, t, t, 0, hh, hd)
        
        // side horizontals
        addBar(t, t, d, -hw, -hh, 0); addBar(t, t, d, -hw, hh, 0)
        addBar(t, t, d, hw, -hh, 0);  addBar(t, t, d, hw, hh, 0)
        
        return root
    }
}


// MARK: - Delegates

extension ARManager: ARSCNViewDelegate {
    // executes once
    func renderer(_ renderer: SCNSceneRenderer, nodeFor anchor: ARAnchor) -> SCNNode? {
        guard let meshAnchor = anchor as? ARMeshAnchor else { return nil }
        let node = SCNNode()
        
        // build occlusion geometry
        let geo = SCNGeometry(arGeometry: meshAnchor.geometry)
        geo.materials = [ARManager.occlusionMaterial]
        node.geometry = geo
        return node
    }
    
    // executes every frame
    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
        guard let meshAnchor = anchor as? ARMeshAnchor else { return }
        
        node.geometry = SCNGeometry(arGeometry: meshAnchor.geometry)
        node.geometry?.materials = [ARManager.occlusionMaterial]
    }
}


// MARK: - Utilities

// convert ARMeshGeometry to SCNGeometry for SceneKit rendering
extension SCNGeometry {
    convenience init(arGeometry: ARMeshGeometry) {
        let vertices = arGeometry.vertices
        let normals = arGeometry.normals
        let faces = arGeometry.faces
        
        let vertexSource = SCNGeometrySource(buffer: vertices.buffer, vertexFormat: vertices.format,
                                             semantic: .vertex, vertexCount: vertices.count,
                                             dataOffset: vertices.offset, dataStride: vertices.stride)
        let normalSource = SCNGeometrySource(buffer: normals.buffer, vertexFormat: normals.format,
                                             semantic: .normal, vertexCount: normals.count,
                                             dataOffset: normals.offset, dataStride: normals.stride)
        
        let faceData = Data(bytes: faces.buffer.contents(), count: faces.buffer.length)
        let geometryElement = SCNGeometryElement(data: faceData, primitiveType: .triangles,
                                                 primitiveCount: faces.count, bytesPerIndex: faces.bytesPerIndex)
        
        self.init(sources: [vertexSource, normalSource], elements: [geometryElement])
    }
}
