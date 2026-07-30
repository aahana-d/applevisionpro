//
//  ARViewContainer.swift
//  ARiPhoneV2
//
//  Created by Donny Weintz on 2/7/26.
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
        
        // enable occlusion to hide detections behind real objects
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh
        }
        
        // enable horizontal plane detection so boxes can only be placed on flat surfaces
        config.planeDetection = .horizontal
        
        // turns on camera to start AR experience
        view.session.run(config)
        
        return view
    }
    
    // function that SwiftUI calls every time it wants to update the view
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
