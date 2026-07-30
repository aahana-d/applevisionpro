import ARKit
import CoreML
import Vision
import RealityKit
import SwiftUI

@MainActor
@Observable
final class YOLOObjectDetector {

    // MARK: - Configuration

    /// Filename of your .mlpackage / .mlmodel (without extension).
    static let modelFileName = "yolov8n_rooms"   // ← change to your model name

    /// Minimum confidence to report a detection.
    var confidenceThreshold: Float = 0.40

    /// Maximum IoU overlap before NMS suppression.
    var iouThreshold: Float = 0.45

    /// How many seconds between inference passes (limits CPU/GPU load).
    var inferenceInterval: TimeInterval = 0.5

    // MARK: - Published state

    /// Most recent detections; updated on MainActor.
    private(set) var detections: [DetectedObject] = []

    /// True while the camera pipeline is running.
    private(set) var isRunning = false

    // MARK: - Private

    private var visionModel: VNCoreMLModel?
    private var cameraSession: ARKitSession?
    private var cameraProvider: CameraFrameProvider?
    private var processingTask: Task<Void, Never>?
    private var lastInferenceTime: Date = .distantPast

    // Maps COCO/custom class names → ObjectCategory
    private static let labelMap: [String: ObjectCategory] = [
        "microscope":   .microscope,
        "3d printer":   .printer3D,
        "printer":      .printer3D,
        "oscilloscope": .oscilloscope,
        "monitor":      .computer,
        "computer":     .computer,
        "laptop":       .computer,
        "centrifuge":   .centrifuge,
        "beaker":       .beaker,
        "bottle":       .beaker,    // COCO bottle → beaker proxy
        "vase":         .beaker,
        "cabinet":      .cabinet,
        "refrigerator": .cabinet,
        "desk":         .desk,
        "dining table": .desk,      // COCO dining table → desk proxy
        "chair":        .chair,
        "couch":        .other,
        "person":       .other
    ]

    // MARK: - Setup

    func loadModel() {
        guard visionModel == nil else { return }

        // Attempt to load a compiled model from the app bundle.
        // If the model file is missing we print a warning but don't crash —
        // the detector simply produces no detections.
        guard let modelURL = Bundle.main.url(forResource: Self.modelFileName,
                                             withExtension: "mlmodelc")
                          ?? Bundle.main.url(forResource: Self.modelFileName,
                                             withExtension: "mlpackage") else {
            print("""
            YOLOObjectDetector:   Model '\(Self.modelFileName)' not found in bundle.
            Place your exported YOLOv8 CoreML model in the Xcode project and set
            YOLOObjectDetector.modelFileName to its filename (without extension).
            The detector will produce no results until a model is present.
            """)
            return
        }

        do {
            let config = MLModelConfiguration()
            config.computeUnits = .cpuAndNeuralEngine   // Use ANE when available
            let mlModel = try MLModel(contentsOf: modelURL, configuration: config)
            visionModel = try VNCoreMLModel(for: mlModel)
            print("YOLOObjectDetector: model loaded from \(modelURL.lastPathComponent)")
        } catch {
            print("YOLOObjectDetector: failed to load model — \(error)")
        }
    }

    // MARK: - Session

    func start() async {
        guard !isRunning else { return }
        loadModel()

        guard CameraFrameProvider.isSupported else {
            print("YOLOObjectDetector: CameraFrameProvider not supported")
            return
        }

        let provider = CameraFrameProvider()
        let session  = ARKitSession()
        self.cameraProvider = provider
        self.cameraSession  = session

        do {
            let auth = await session.requestAuthorization(for: [.cameraAccess])
            guard auth[.cameraAccess] == .allowed else {
                print("YOLOObjectDetector: camera permission denied")
                return
            }
            try await session.run([provider])
            isRunning = true
            print("YOLOObjectDetector: camera session started")
            startProcessing()
        } catch {
            print("YOLOObjectDetector: session error \(error)")
        }
    }

    func stop() {
        processingTask?.cancel()
        processingTask = nil
        cameraSession?.stop()
        isRunning = false
    }

    // MARK: - Frame processing loop

    private func startProcessing() {
        guard let provider = cameraProvider else { return }
        processingTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            // Use the left camera stream; both eyes share the same physical
            // camera bus on Apple Vision Pro.
            for await frame in provider.cameraFrameUpdates(for: .left) {
                if Task.isCancelled { break }

                let now = Date()
                let interval = now.timeIntervalSince(await self.lastInferenceTime)
                guard interval >= await self.inferenceInterval else { continue }
                await MainActor.run { self.lastInferenceTime = now }

                await self.runInference(on: frame.sample.pixelBuffer)
            }
        }
    }

    // MARK: - Inference

    private func runInference(on pixelBuffer: CVPixelBuffer) async {
        guard let model = await visionModel else { return }

        let request = VNCoreMLRequest(model: model) { [weak self] request, error in
            if let error { print("YOLOObjectDetector: inference error \(error)"); return }
            guard let self,
                  let results = request.results as? [VNRecognizedObjectObservation] else { return }
            Task { @MainActor in
                self.detections = results.compactMap { self.mapObservation($0) }
            }
        }
        request.imageCropAndScaleOption = .scaleFit

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        try? handler.perform([request])
    }

    // MARK: - Observation → DetectedObject mapping

    private func mapObservation(_ obs: VNRecognizedObjectObservation) -> DetectedObject? {
        guard let topLabel = obs.labels.first,
              Float(topLabel.confidence) >= confidenceThreshold else { return nil }

        let labelLower = topLabel.identifier.lowercased()
        let category   = Self.labelMap.first { labelLower.contains($0.key) }?.value ?? .other

        // Bounding box is in normalised image coordinates (origin bottom-left).
        // We convert to a rough 3D bounding box centred on the camera ray at ~1 m
        // depth — good enough for change-detection proximity matching.
        let bb2d   = obs.boundingBox
        let cx     = Float(bb2d.midX) * 2 - 1         // [-1, 1]
        let cy     = Float(bb2d.midY) * 2 - 1
        let depth  = Float(1.0)                         // assumed 1 m
        let pos3D  = SIMD3<Float>(cx * depth, cy * depth, -depth)

        let extent = SIMD3<Float>(Float(bb2d.width), Float(bb2d.height), 0.3)
        let bbox   = BoundingBox3D(center: pos3D, extent: extent)

        return DetectedObject(
            id:           UUID(),
            name:         topLabel.identifier,
            category:     category,
            position:     pos3D,
            confidence:   Float(topLabel.confidence),
            orientation:  nil,
            boundingBox3D: bbox
        )
    }
}
