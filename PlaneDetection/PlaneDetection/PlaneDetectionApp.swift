//
//  PlaneDetectionApp.swift
//  PlaneDetection
//
//  Created by Khue Ngoc Minh Pham on 2/12/26.
//

import SwiftUI

@main
struct PlaneDetectionApp: App {

    @State private var appModel = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
        }

        // Place this below your WindowGroup
        ImmersiveSpace(id: "ImmersivePlaneDetection") {
            PlaneDetectionView()
        }
    }
}
