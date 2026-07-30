//
//  Untitled.swift
//  immersiveBox
//
//  Created by Nived Ambadipudi on 2/1/26.
//

import SwiftUI
import RealityKit

struct ImmersiveView: View {
    var body: some View {
        RealityView { content in
            // A simple box
            let box = ModelEntity(
                mesh: .generateBox(size: 0.2),
                materials: [SimpleMaterial(color: .blue, isMetallic: false)]
            )

            // Anchor in world space, 1 meter in front of where the immersive space starts
            let anchor = AnchorEntity(world: SIMD3<Float>(0, 0, -1.0))
            anchor.addChild(box)

            content.add(anchor)
        }
    }
}
