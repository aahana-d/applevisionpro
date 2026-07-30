//
//  ARViewContainer.swift
//  ARiPhoneV3
//
//  Created by Donny Weintz on 2/15/26.
//

import SwiftUI
import ARKit
import SceneKit

struct ARViewContainer: UIViewRepresentable {
    var arManager: ARManager
    
    func makeUIView(context: Context) -> ARSCNView {
        // initialize blank AR view
        let view = ARSCNView(frame: .zero)
        
        // hand the view to the session manager (ARManager object)
        arManager.sceneView = view
        
        view.delegate = arManager
        view.session = arManager.session
        view.autoenablesDefaultLighting = true
        
        // configure ARKit World Tracking
        let config = ARWorldTrackingConfiguration()
        
        // enable mesh classification
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) {
            config.sceneReconstruction = .meshWithClassification
        } else {
            // fallback for non-LiDAR
            config.sceneReconstruction = .mesh
        }
        
        // detect horizontal and vertical planes to help anchors stabilize
        config.planeDetection = [.horizontal, .vertical]
        
        // turns on camera to start AR experience
        view.session.run(config)
        
        return view
    }
    
    // function that SwiftUI calls every time it wants to update the view
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
