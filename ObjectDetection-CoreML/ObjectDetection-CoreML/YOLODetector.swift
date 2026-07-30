//
//  YOLODetector.swift
//  ObjectDetection-CoreML
//
//  Runs a YOLO Core ML model (e.g. YOLOv8) on camera frames and returns detections.
//  Expects a model that takes an image and outputs a tensor of shape (1, 84, 8400)
//  or similar: 4 box coords (cx, cy, w, h) + 80 class scores per prediction.
//

import Foundation
import CoreML
import Vision
import UIKit

/// One detected object: bounding box in normalized [0,1] coordinates, label, confidence.
struct Detection {
    let rect: CGRect
    let label: String
    let confidence: Float
}

/// Loads a YOLO Core ML model and runs inference with NMS.
final class YOLODetector {

    /// COCO class names (80 classes). Replace if your model uses different labels.
    private static let cocoLabels = [
        "person", "bicycle", "car", "motorcycle", "airplane", "bus", "train",
        "truck", "boat", "traffic light", "fire hydrant", "stop sign", "parking meter",
        "bench", "bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear",
        "zebra", "giraffe", "backpack", "umbrella", "handbag", "tie", "suitcase",
        "frisbee", "skis", "snowboard", "sports ball", "kite", "baseball bat",
        "baseball glove", "skateboard", "surfboard", "tennis racket", "bottle",
        "wine glass", "cup", "fork", "knife", "spoon", "bowl", "banana", "apple",
        "sandwich", "orange", "broccoli", "carrot", "hot dog", "pizza", "donut",
        "cake", "chair", "couch", "potted plant", "bed", "dining table", "toilet",
        "tv", "laptop", "mouse", "remote", "keyboard", "cell phone", "microwave",
        "oven", "toaster", "sink", "refrigerator", "book", "clock", "vase",
        "scissors", "teddy bear", "hair drier", "toothbrush"
    ]

    private let model: VNCoreMLModel?
    private let inputSize = 640
    private let confidenceThreshold: Float = 0.5
    private let nmsThreshold: Float = 0.45
    private let maxDetections = 50
    private let inferenceQueue = DispatchQueue(label: "yolo-inference")
    
    /// Whitelist of allowed class names. If nil, all classes are allowed.
    /// Set this to limit detections to specific objects.
    var allowedClasses: Set<String>? = nil

    init(modelName: String = "YOLOv8", allowedClasses: Set<String>? = nil) {
        self.model = Self.loadModel(named: modelName)
        self.allowedClasses = allowedClasses
    }

    private static func loadModel(named name: String) -> VNCoreMLModel? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mlmodelc")
            ?? Bundle.main.url(forResource: name, withExtension: "mlpackage") else {
            return nil
        }
        guard let mlModel = try? MLModel(contentsOf: url) else {
            return nil
        }
        return try? VNCoreMLModel(for: mlModel)
    }

    /// Returns true if a YOLO model was loaded successfully.
    var isModelLoaded: Bool { model != nil }

    /// Run detection on a pixel buffer. Call from a background queue.
    /// Completion is called on the same queue you call from (dispatch to main for UI).
    func detect(pixelBuffer: CVPixelBuffer, completion: @escaping ([Detection]) -> Void) {
        guard let model = model else {
            completion([])
            return
        }

        let request = VNCoreMLRequest(model: model) { [weak self] request, error in
            guard let self = self else { return }
            if let error = error {
                print("YOLO request error: \(error)")
                completion([])
                return
            }
            let detections = self.parseResults(request.results, imageWidth: CVPixelBufferGetWidth(pixelBuffer), imageHeight: CVPixelBufferGetHeight(pixelBuffer))
            completion(detections)
        }
        request.imageCropAndScaleOption = .scaleFill

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        do {
            try handler.perform([request])
        } catch {
            print("YOLO perform error: \(error)")
            completion([])
        }
    }

    /// Parse VNRecognizedObjectObservation (if model returns that) or raw MLMultiArray.
    private func parseResults(_ results: [Any]?, imageWidth: Int, imageHeight: Int) -> [Detection] {
        if let observations = results as? [VNRecognizedObjectObservation], !observations.isEmpty {
            return observations.compactMap { obs in
                guard let top = obs.labels.first, top.confidence >= confidenceThreshold else { return nil }
                let rect = obs.boundingBox
                // VN uses bottom-left origin; convert to top-left and scale to [0,1] for overlay.
                let y = 1.0 - rect.origin.y - rect.height
                return Detection(
                    rect: CGRect(x: rect.origin.x, y: y, width: rect.width, height: rect.height),
                    label: top.identifier,
                    confidence: top.confidence
                )
            }
        }

        // Raw YOLO tensor: find the first MLMultiArray output.
        guard let observations = results as? [VNCoreMLFeatureValueObservation],
              let first = observations.first,
              let multiArray = first.featureValue.multiArrayValue else {
            return []
        }

        return parseYOLOOutput(multiArray, imageWidth: imageWidth, imageHeight: imageHeight)
    }

    /// Parse (1, 84, 8400) or (1, 8400, 84) style output: 4 box + 80 class scores.
    private func parseYOLOOutput(_ array: MLMultiArray, imageWidth: Int, imageHeight: Int) -> [Detection] {
        let shape = array.shape.map { $0.intValue }
        guard shape.count >= 2 else { return [] }

        // (1, 84, 8400): 84 channels, 8400 predictions -> value at [0, ch, i]
        // (1, 8400, 84): 8400 predictions, 84 values -> value at [0, i, ch]
        let isChannelsMiddle = shape.count == 3 && shape[1] < shape[2]
        let numPredictions = isChannelsMiddle ? shape[2] : shape[1]
        let numValuesPerPrediction = isChannelsMiddle ? shape[1] : shape[2]
        let numClasses = numValuesPerPrediction - 4
        guard numClasses > 0 else { return [] }

        var candidates: [(rect: CGRect, classIndex: Int, score: Float)] = []

        for i in 0..<numPredictions {
            func value(_ ch: Int) -> Float {
                if isChannelsMiddle {
                    return array[[0, ch, i] as [NSNumber]].floatValue
                } else {
                    return array[[0, i, ch] as [NSNumber]].floatValue
                }
            }

            let cx = value(0)
            let cy = value(1)
            let w = value(2)
            let h = value(3)

            var bestClass = 0
            var bestScore: Float = 0
            for c in 0..<numClasses {
                let s = value(4 + c)
                if s > bestScore {
                    bestScore = s
                    bestClass = c
                }
            }

            if bestScore < confidenceThreshold { continue }

            // YOLO outputs are typically normalized 0..1 (center x,y and w,h). Convert to rect.
            let x = (cx - w / 2)
            let y = (cy - h / 2)
            let rect = CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h))
            candidates.append((rect, bestClass, bestScore))
        }

        let kept = nms(candidates, threshold: nmsThreshold)
        return kept.prefix(maxDetections)
            .compactMap { item -> Detection? in
                let label = item.classIndex < Self.cocoLabels.count ? Self.cocoLabels[item.classIndex] : "class_\(item.classIndex)"
                
                // Filter by allowed classes if whitelist is set
                if let allowed = allowedClasses, !allowed.contains(label) {
                    return nil
                }
                
                return Detection(rect: item.rect, label: label, confidence: item.score)
            }
    }

    private func nms(_ candidates: [(rect: CGRect, classIndex: Int, score: Float)], threshold: Float) -> [(rect: CGRect, classIndex: Int, score: Float)] {
        let sorted = candidates.sorted { $0.score > $1.score }
        var kept: [(rect: CGRect, classIndex: Int, score: Float)] = []
        for c in sorted {
            let overlap = kept.contains { other in
                c.classIndex == other.classIndex && iou(c.rect, other.rect) > threshold
            }
            if !overlap {
                kept.append(c)
            }
        }
        return kept
    }

    private func iou(_ a: CGRect, _ b: CGRect) -> Float {
        let inter = a.intersection(b)
        guard inter.width > 0, inter.height > 0 else { return 0 }
        let areaA = a.width * a.height
        let areaB = b.width * b.height
        let interArea = inter.width * inter.height
        return Float(interArea / (areaA + areaB - interArea))
    }
}
