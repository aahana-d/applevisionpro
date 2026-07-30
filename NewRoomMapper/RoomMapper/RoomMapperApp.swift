//
//  RoomMapperApp.swift
//  RoomMapper
//
//  Created by Khue Ngoc Minh Pham on 2/13/26.
//

import SwiftUI

@main
struct RoomMapperApp: App {
    @State private var meshManager = MeshManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
        }

        ImmersiveSpace(id: "RoomMappingSpace") {
            RoomMappingView()
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
    }
}
