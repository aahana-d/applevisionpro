//
//  VisionProAppApp.swift
//  VisionProApp
//
//  Created by Donny Weintz on 1/24/26.
//
//  This file defines the entry point to the app. It defines the scenes that are displayed in the app. The ContentView is the app's home screen. It is a 2D window that serves as the control panel for the app. The ImmersiveView is the 3D view that allows for the use of ARKit.

import SwiftUI

@main
struct VisionProApp: App {
    // create an instance of the appModel class
    @State private var appModel = AppModel()

    var body: some Scene {
        // define the main 2D window
        WindowGroup {
            ContentView()
                .environment(appModel)
        }
        .defaultSize(width: 450, height: 400)
        .windowResizability(.automatic)

        // define the immersive space
        ImmersiveSpace(id: "ImmersiveSpace") {
            ImmersiveView()
                .environment(appModel)
        }
    }
}
