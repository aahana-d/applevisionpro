//
//  ImmersiveView.swift
//  VisionProApp
//
//  Created by Donny Weintz on 1/24/26.
//
//  This file defines some starter code for updating detected object labels and displaying them in the ImmersiveView.

import SwiftUI
import RealityKit

struct ImmersiveView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        // RealityView with attachments enabled
        RealityView { content, attachments in
            // setup initial 3D content if needed
            
        } update: { content, attachments in
            // update labels as ARKit detects new objects
            for object in appModel.detectedObjects {
                if let labelEntity = attachments.entity(for: object.id) {
                    labelEntity.position = object.position
                    
                    // add to the scene if not already added
                    if labelEntity.parent == nil {
                        content.add(labelEntity)
                    }
                }
            }
        } attachments: {
            // generate SwiftUI views for each detected object
            ForEach(appModel.detectedObjects) { object in
                Attachment(id: object.id) {
                    Text(object.name)
                        .font(.title)
                        .padding()
                        .background(.ultraThinMaterial)
                        .cornerRadius(12)
                        .shadow(radius: 5)
                }
            }
        }
    }
}

#Preview(immersionStyle: .mixed) {
    ImmersiveView()
        .environment(AppModel())
}
