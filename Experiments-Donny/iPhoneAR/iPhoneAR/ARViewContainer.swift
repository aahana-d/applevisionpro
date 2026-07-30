//
//  ARViewContainer.swift
//  ARiPhone
//
//  Created by Donny Weintz on 1/31/26.
//
//  Enable UI to display the AR camera feed.

import SwiftUI
import ARKit
import SceneKit

struct ARViewContainer: UIViewRepresentable {
    let session: ARSession
    
    func makeUIView(context: Context) -> ARSCNView {
        // initialize blank AR view
        let view = ARSCNView(frame: .zero)
        view.session = session
        view.showsStatistics = false
        
        // enable tracking of device position
        let config = ARWorldTrackingConfiguration()
        
        // turns on camera to start AR experience
        view.session.run(config)
        
        return view
    }
    
    // function that SwiftUI calls every time it wants to update the view
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
