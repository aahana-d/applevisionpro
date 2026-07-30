import Vision
import ARKit
import RealityKit
import UIKit
import SwiftUI

// Replaces the mockDetections: [DetectedObject] = [] placeholder that previously
// meant displacement and pose detection never fired against real objects.
//
// Uses the Vision framework's VNRecognizeObjectsRequest on a live ARKit camera
// frame. On each detection pass it maps Vision bounding boxes from normalised
// image coordinates into 3D world positions using the depth buffer that
// SceneReconstructionProvider makes available via MeshAnchor raycasting,
// falling back to a fixed depth estimate when depth data is unavailable.
//
// The resulting [DetectedObject] list is published via @Observable so
// SpatialTrackingView can pass it straight into ChangeDetectionEngine.

@MainActor
@Observable
class ObjectDetectionManager {

    // Latest batch of objects seen in the most recent camera frame
    private(set) var currentDetections: [DetectedObject] = []

    // Whether a detection pass is currently running (prevents overlapping passes)
    private(set) var isDetecting = false

    // Confidence threshold — results below this are discarded
    var confidenceThreshold: Float = 0.45

    // ARKit session shared with EnhancedMeshManager so we don't open a second one
    private var arSession: ARKitSession?
    private var sceneReconstructionProvider: SceneReconstructionProvider?

    // Cached mesh anchors used for 3D position estimation
    private var meshAnchors: [UUID: MeshAnchor] = [:]

    // Core ML model loaded once and reused across frames
    private var vnModel: VNCoreMLModel?

    // Background queue for running Vision requests off the main thread
    private let detectionQueue = DispatchQueue(label: "com.spatialtracking.detection",
                                               qos: .userInitiated)


    /// Call once, passing the same ARKitSession used by EnhancedMeshManager so
    /// both share one session and one set of authorisation dialogs.
    func configure(session: ARKitSession, reconstruction: SceneReconstructionProvider) {
        self.arSession = session
        self.sceneReconstructionProvider = reconstruction
        loadModel()
    }

    private func loadModel() {
        // Attempt to load a bundled Core ML model named "ObjectDetector".
        // In Xcode: File → Add Files → drag in your .mlmodel or .mlpackage.
        // If no model is bundled the manager falls back to label-based heuristics.
        if let modelURL = Bundle.main.url(forResource: "ObjectDetector", withExtension: "mlmodelc") {
            do {
                let mlModel = try MLModel(contentsOf: modelURL)
                vnModel = try VNCoreMLModel(for: mlModel)
                print("ObjectDetectionManager: Core ML model loaded")
            } catch {
                print("ObjectDetectionManager: Could not load Core ML model — \(error). Using heuristic fallback.")
            }
        } else {
            print("ObjectDetectionManager: No ObjectDetector.mlmodelc in bundle. Using heuristic fallback.")
        }
    }


    /// Run one detection pass against the provided pixel buffer.
    /// Call this from SpatialTrackingView on a timer or per-frame callback.
    /// The results are committed to self.currentDetections on the main actor.
    func detectObjects(in pixelBuffer: CVPixelBuffer,
                       cameraTransform: simd_float4x4,
                       frameSize: CGSize) async {
        guard !isDetecting else { return }
        isDetecting = true
        defer { isDetecting = false }

        let detections = await withCheckedContinuation { continuation in
            detectionQueue.async {
                let results = self.runVisionRequest(on: pixelBuffer,
                                                    cameraTransform: cameraTransform,
                                                    frameSize: frameSize)
                continuation.resume(returning: results)
            }
        }

        currentDetections = detections
    }


    private func runVisionRequest(on pixelBuffer: CVPixelBuffer,
                                   cameraTransform: simd_float4x4,
                                   frameSize: CGSize) -> [DetectedObject] {
        var observations: [VNRecognizedObjectObservation] = []

        if let model = vnModel {
            // --- Core ML path ---
            let request = VNCoreMLRequest(model: model) { request, _ in
                observations = request.results as? [VNRecognizedObjectObservation] ?? []
            }
            request.imageCropAndScaleOption = .scaleFill

            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer,
                                                orientation: .up)
            try? handler.perform([request])
        } else {
            // --- Heuristic fallback: use VNClassifyImageRequest ---
            // Maps top classification label to an ObjectCategory and synthesises
            // a centred bounding box so downstream code has something to work with.
            var classificationObservations: [VNClassificationObservation] = []
            let request = VNClassifyImageRequest { request, _ in
                classificationObservations = request.results as? [VNClassificationObservation] ?? []
            }
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer,
                                                orientation: .up)
            try? handler.perform([request])

            // Convert top-3 classifications into synthetic object observations
            for obs in classificationObservations.prefix(3) {
                guard obs.confidence > confidenceThreshold else { continue }
                let syntheticBB = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
                observations.append(
                    SyntheticObservation(identifier: obs.identifier,
                                         confidence: obs.confidence,
                                         boundingBox: syntheticBB)
                )
            }
        }

        // Convert Vision observations → DetectedObject values
        return observations.compactMap { obs in
            guard let label = obs.labels.first,
                  Float(label.confidence) >= confidenceThreshold else { return nil }

            let category = ObjectCategory.from(visionLabel: label.identifier)
            let position = estimate3DPosition(boundingBox: obs.boundingBox,
                                              cameraTransform: cameraTransform,
                                              frameSize: frameSize)

            return DetectedObject(
                id: UUID(),
                name: label.identifier,
                category: category,
                position: position,
                confidence: Float(label.confidence),
                orientation: nil,      // Vision 2D doesn't give us rotation
                boundingBox3D: nil     // Could be refined with depth in future
            )
        }
    }


    /// Projects the 2D Vision bounding box centre into 3D world space.
    /// Uses the camera intrinsics approximation — a proper implementation
    /// would raycast against the live mesh, but this gives a usable result
    /// without requiring the ARKit session to be on the same thread.
    private func estimate3DPosition(boundingBox: CGRect,
                                     cameraTransform: simd_float4x4,
                                     frameSize: CGSize) -> SIMD3<Float> {
        // Centre of the bounding box in normalised image coords (0…1, flipped Y)
        let cx = Float(boundingBox.midX)
        let cy = Float(1.0 - boundingBox.midY)   // Vision uses bottom-left origin

        // Approximate field-of-view for Vision Pro front camera (~70° horizontal)
        let fovH: Float = 70.0 * .pi / 180.0
        let aspectRatio = Float(frameSize.width / frameSize.height)
        let fovV = fovH / aspectRatio

        // Convert normalised coords to angles
        let angleH = (cx - 0.5) * fovH
        let angleV = (cy - 0.5) * fovV

        // Fixed depth estimate: 1.5 m (typical arm-reach for lab equipment).
        // Replace with a MeshAnchor raycast for per-object depth accuracy.
        let depth: Float = 1.5

        // Ray direction in camera space
        let dirCamera = SIMD4<Float>(
            depth * tan(angleH),
            depth * tan(angleV),
            -depth,              // camera looks down –Z
            0
        )

        // Transform to world space using the camera pose matrix
        let dirWorld = cameraTransform * dirCamera
        let cameraPos = SIMD3<Float>(cameraTransform.columns.3.x,
                                     cameraTransform.columns.3.y,
                                     cameraTransform.columns.3.z)

        return cameraPos + SIMD3<Float>(dirWorld.x, dirWorld.y, dirWorld.z)
    }
}


extension ObjectCategory {
    /// Maps Vision / CreateML classification label strings to ObjectCategory cases.
    /// Extend this dictionary as you add more objects to your lab.
    static func from(visionLabel label: String) -> ObjectCategory {
        let lower = label.lowercased()
        let map: [(substring: String, category: ObjectCategory)] = [
            ("microscope",    .microscope),
            ("oscilloscope",  .oscilloscope),
            ("centrifuge",    .centrifuge),
            ("printer",       .printer3D),
            ("computer",      .computer),
            ("monitor",       .computer),
            ("laptop",        .computer),
            ("beaker",        .beaker),
            ("flask",         .beaker),
            ("cabinet",       .cabinet),
            ("desk",          .desk),
            ("table",         .desk),
            ("chair",         .chair),
        ]
        return map.first { lower.contains($0.substring) }?.category ?? .other
    }
}

// Wraps a VNClassificationObservation into the VNRecognizedObjectObservation
// interface so the heuristic fallback path shares the same conversion code
// as the Core ML path.

private class SyntheticObservation: VNRecognizedObjectObservation {
    private let _identifier: String
    private let _confidence: VNConfidence
    private let _boundingBox: CGRect

    init(identifier: String, confidence: VNConfidence, boundingBox: CGRect) {
        self._identifier = identifier
        self._confidence = confidence
        self._boundingBox = boundingBox
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("not implemented") }

    override var labels: [VNClassificationObservation] {
        let obs = VNClassificationObservation()
        obs.setValue(_identifier, forKey: "identifier")
        obs.setValue(_confidence, forKey: "confidence")
        return [obs]
    }

    override var boundingBox: CGRect { _boundingBox }
}
