//
//  immersiveBoxApp.swift
//  immersiveBox
//
//  Created by Nived Ambadipudi on 2/1/26.
//

import SwiftUI

@main
struct immersiveBoxApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }

        ImmersiveSpace(id: "ImmersiveSpace") {
            ImmersiveView()
        }
    }
}

