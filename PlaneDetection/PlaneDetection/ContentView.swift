//
//  ContentView.swift
//  PlaneDetection
//
//  Created by Khue Ngoc Minh Pham on 2/12/26.
//
import SwiftUI
import RealityKit
import ARKit

struct ContentView: View {
    @Environment(\.openImmersiveSpace) var openImmersiveSpace

    var body: some View {
        VStack(spacing: 20) {
            Text("Surface Placer")
                .font(.largeTitle)
            
            Button("Start Detecting Planes") {
                Task {
                    await openImmersiveSpace(id: "ImmersivePlaneDetection")
                }
            }
        }
        .padding()
    }
}
