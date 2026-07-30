//
//  PixelBufferPreview.swift
//  SimulatorYolo
//
//  Created by Nived Ambadipudi on 2/8/26.
//

import SwiftUI
import CoreImage
import CoreVideo

struct PixelBufferPreview: View {

    let pixelBuffer: CVPixelBuffer?
    private let context = CIContext()

    var body: some View {
        Group {
            if let pb = pixelBuffer {

                let ci = CIImage(cvPixelBuffer: pb)

                if let cg = context.createCGImage(ci, from: ci.extent) {
                    Image(decorative: cg, scale: 1)
                        .resizable()
                        .scaledToFit()
                } else {
                    Text("Render failed")
                }

            } else {
                Text("No frame")
            }
        }
    }
}
