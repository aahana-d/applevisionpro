//
//  ContentView.swift
//  immersiveBox
//
//  Created by Nived Ambadipudi on 2/1/26.
//

import SwiftUI

struct ContentView: View {
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace

    var body: some View {
        VStack(spacing: 16) {
            Text("Immersive Box Demo")

            Button("Enter Immersive Space") {
                Task {
                    await openImmersiveSpace(id: "ImmersiveSpace")
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}
