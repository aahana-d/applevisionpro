//
//  ContentView.swift
//  RoomMapper
//
//  Created by Khue Ngoc Minh Pham on 2/13/26.
//


//
//  ContentView.swift
//  RoomMapper
//
//  Created by Khue Ngoc Minh Pham on 2/13/26.
//

import SwiftUI

struct ContentView: View {
    @Environment(\.openImmersiveSpace) var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) var dismissImmersiveSpace
    
    @State private var isImmersiveSpaceShown = false
    
    var body: some View {
        VStack(spacing: 30) {
            Text("Room Mapper") // opening title screen
                .font(.extraLargeTitle)
                .padding()
            
            Text("Basic Room Mesh Visualization")
                .font(.title2)
                .foregroundStyle(.secondary)
            
            Button(action: {
                Task {
                    if isImmersiveSpaceShown {
                        await dismissImmersiveSpace()
                        isImmersiveSpaceShown = false
                    } else {
                        let result = await openImmersiveSpace(id: "RoomMappingSpace")
                        switch result { // checks success of opening immersive space
                        case .opened:
                            isImmersiveSpaceShown = true
                            print("Success")
                        case .error:
                            print("Error")
                        case .userCancelled:
                            print("User cancelled")
                        @unknown default:
                            break
                        }
                    }
                }
            }) {
                Text(isImmersiveSpaceShown ? "Exit Room Mapping" : "Start Room Mapping") // activates button to begin mesh generation
                    .font(.title3)
                    .padding()
                    .frame(minWidth: 250)
            }
            .buttonStyle(.borderedProminent)
            
            VStack(alignment: .leading, spacing: 12) {
                Text("Features:")
                    .font(.headline)
                
                Label("Real-time mesh reconstruction", systemImage: "square.grid.3x3.fill")
                Label("Wireframe visualization", systemImage: "cube.transparent")
                Label("Spatial mapping", systemImage: "map.fill")
            }
            .padding()
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding()
    }
}

#Preview(windowStyle: .automatic){ // preview in xcode for testing UI visuals
    ContentView()
}
