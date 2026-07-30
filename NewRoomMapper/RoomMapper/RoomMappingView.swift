
//  RoomMappingView.swift
//  RoomMapper
//
//  Created by Khue Ngoc Minh Pham on 2/13/26.
//

import SwiftUI
import RealityKit

struct RoomMappingView: View {
    @State private var meshManager = MeshManager()
   
    var body: some View {
        RealityView { content in
            content.add(meshManager.rootEntity)
        }
        .task {
            await meshManager.startSession()
        }
        .onDisappear {
            meshManager.stopSession()
        }
    }
}

#Preview {
    RoomMappingView()
}
