//
//  YOLOModelRunner.swift
//  SimulatorYolo
//
//  Created by Nived Ambadipudi on 2/8/26.
//

import Vision
import CoreML
import CoreVideo

struct DetectionBox: Identifiable {
    let id = UUID()
    let label: String
    let confidence: Float
    let rect: CGRect
}

final class YOLOModelRunner {

    private let request: VNCoreMLRequest

    init?() {
        // 🔴 CHANGE "yolo11n" to your generated model class name if needed
        guard let model = try? VNCoreMLModel(for: yolo11n().model) else {
            print("Failed loading model")
            return nil
        }

        let req = VNCoreMLRequest(model: model)
        req.imageCropAndScaleOption = .scaleFill
        request = req
    }

    func detect(pixelBuffer: CVPixelBuffer) -> [DetectionBox] {

        let handler = VNImageRequestHandler(
            cvPixelBuffer: pixelBuffer,
            orientation: .up
        )

        do {
            try handler.perform([request])
        } catch {
            print("Vision error:", error)
            return []
        }

        let results = (request.results as? [VNRecognizedObjectObservation]) ?? []

        return results.map { obs in
            let top = obs.labels.first
            return DetectionBox(
                label: top?.identifier ?? "obj",
                confidence: top?.confidence ?? 0,
                rect: obs.boundingBox
            )
        }
    }
}
