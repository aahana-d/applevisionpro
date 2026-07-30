//
//  ContentView.swift
//  VisionProApp
//
//  Created by Donny Weintz on 1/24/26.
//
//  This file creates the ContentView View for the app. It defines a window that will be launched upon entry to the app. From there, the user can toggle the "Start Detection" button to launch an immersive space where they can see object detections in their surroundings.

import SwiftUI
import RealityKit
import RealityKitContent
import ARKit

// define view
struct ContentView: View {
    // define environment variables to access data from other classes/views
    @Environment(AppModel.self) private var appModel
    @Environment(\.openImmersiveSpace) var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) var dismissImmersiveSpace
    
    // define app start window
    var body: some View {
        VStack(spacing: 20) {
            // display app title
            Text("VIP IPAA Vision Pro")
                .font(.largeTitle)
                .bold()
                .multilineTextAlignment(.center)
            
            // display app instructions
            Text("Tap the button below to enable the immersive space and begin detecting objects in your surroundings.")
                .multilineTextAlignment(.center)
                .padding()
            
            // configure immersive space button toggle
            Button(appModel.isImmersiveSpaceOpen ? "Stop Detection" : "Start Detection") {
                Task {
                    // if the immersive space is open, close it
                    if appModel.isImmersiveSpaceOpen {
                        await dismissImmersiveSpace()
                        appModel.isImmersiveSpaceOpen = false
                    }
                    
                    // if the immersive space is closed, open it
                    else {
                        await openImmersiveSpace(id: "ImmersiveSpace")
                        appModel.isImmersiveSpaceOpen = true
                        await appModel.startARSession()
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(50)
    }
}

// enable Xcode canvas preview
#Preview(windowStyle: .automatic) {
    ContentView()
        .environment(AppModel())
}
