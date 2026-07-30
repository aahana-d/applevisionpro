//
//  ContentView.swift
//  firstApp
//
//  Created by Nived Ambadipudi on 2/1/26.
//

import SwiftUI
import RealityKit

struct ContentView: View {
    var body: some View {
        RealityView { content in
            let box = ModelEntity(mesh: .generateBox(size: 0.1))
            box.position = [0, 0, -0.5]

            let anchor = AnchorEntity(world: .zero)
            anchor.addChild(box)
            content.add(anchor)
        }
    }
}

