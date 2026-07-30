//
//  ARManager.swift
//  ARiPhone
//
//  Created by Donny Weintz on 1/31/26.
//
//  This file handles the main control for the app. It first defines a struct to hold detected objects. It then creates a class called ARManager() which defines the logic and processes for the app. It sets up the Vision framework to make and handle requests for running the CoreML model on camera frames.

import SwiftUI  // framework for UI
import ARKit  // framework for AR
import Vision  // framework for computer vision and analysis
import Combine  // framework for event handling

// data structure to store detected objects
struct DetectedObject: Identifiable {
    let id = UUID()  // unique ID
    let label: String  // object label
    let confidence: Float  // detection confidence
    let boundingBox: CGRect  // bounding box
}

class ARManager: NSObject, ObservableObject, ARSessionDelegate {
    // @Published automatically creates the 'objectWillChange' publisher
    // required by the ObservableObject protocol.
    @Published var detectedObjects: [DetectedObject] = []
    
    // create an ARKit ARSession instance
    let session = ARSession()
    
    // initialize an empty list of Vision request tasks
    private var requests = [VNRequest]()
    
    // initialize processing flag
    private var isProcessing = false
    
    override init() {
        super.init()  // calls init of NSObject class
        session.delegate = self
        setupVision()
    }
    
    // MARK: - Setup Requests
    
    // function to setup Vision requests
    func setupVision() {
        // load model using helper function
        guard let visionModel = loadVisionModel() else { return }
        
        // create the Vision request
        let request = VNCoreMLRequest(model: visionModel) { [weak self] request, _ in
            self?.handleVisionResults(request)
        }
        
        // configure and store
        request.imageCropAndScaleOption = .scaleFill
        self.requests = [request]
    }

    // helper function to load CoreML package
    private func loadVisionModel() -> VNCoreMLModel? {
        do {
            let config = MLModelConfiguration()
            
            // try to load CoreML package (best_updated.pt)
            let mlModel = try best_updated(configuration: config).model
            return try VNCoreMLModel(for: mlModel)
        } catch {
            print("Failed to load CoreML model: \(error.localizedDescription)")
            return nil
        }
    }
    
    // MARK: - ARSession Delegate
    
    // function to run Vision requests on camera frame
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        // throttle: Don't process if still working on the last frame
        guard !isProcessing else { return }
        
        // toggle flag
        isProcessing = true
        
        // get raw pixel data from camera
        let pixelBuffer = frame.capturedImage
        
        // run Vision on a background thread so the AR camera feed doesn't stutter
        DispatchQueue.global(qos: .userInitiated).async {
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right)
            do {
                // attempt to run Vision requests on the image
                try handler.perform(self.requests)
            } catch {
                // if it crashes, print error and toggle flag
                print("Vision error: \(error.localizedDescription)")
                self.isProcessing = false
            }
        }
    }
    
    // MARK: - Handle Results
    
    // function to handle results of Vision requests
    func handleVisionResults(_ request: VNRequest) {
        // accepts the completed requests and attempts to cast into Object Observations
        guard let results = request.results as? [VNRecognizedObjectObservation] else {
            // if results are bad or empty, go back to main thread
            DispatchQueue.main.async {
                self.isProcessing = false
            }
            return
        }
        
        // initialize empty list to hold objects
        var newObjects: [DetectedObject] = []
        
        // loop through every object
        for observation in results {
            // loop through every guess for object class
            for label in observation.labels {
                // if above confidence threshold, add it to list
                if label.confidence > 0.2 {
                    newObjects.append(
                        DetectedObject(
                            label: label.identifier,
                            confidence: label.confidence,
                            boundingBox: observation.boundingBox
                        )
                    )
                }
            }
        }
        
        // update the UI on the Main Thread (Required for @Published)
        DispatchQueue.main.async {
            self.detectedObjects = newObjects
            self.isProcessing = false
        }
    }
}
