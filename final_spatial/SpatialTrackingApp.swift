// SpatialTrackingApp.swift
// Pose / VIP — merged entry point
//
// ARCHITECTURE:
//   Launch screen  → ContentView (RoomMapper — mesh + YOLO)
//   "Change Detection" button → SpatialTrackingContentView (VIP — scan + diff)
//   Back button on VIP page   → returns to ContentView automatically
//
// SHARED STATE:
//   meshManager  — RoomMapper's MeshManager (YOLO pipeline)
//   roomState    — RoomMapper's inventory of detected objects
//   appModel     — VIP AppModel (persistence, change detection, scan workflow)
//
// wireDetector() is called once at launch so VisionObjectDetector can read
// RoomState's filtered objects as its `detections` output.

import SwiftUI

@main
struct SpatialTrackingApp: App {
    @State private var meshManager = MeshManager()
    @State private var roomState   = RoomState()
    @State private var appModel    = AppModel()

    // One CameraManager shared so the camera feed is never duplicated
    @State private var cameraManager = CameraManager()

    var body: some Scene {
        WindowGroup {
            ContentView(meshManager: meshManager,
                        appModel:    appModel,
                        cameraManager: cameraManager)
                .environment(roomState)
                .environment(appModel)
                .task {
                    // Wire the YOLO adapter once, at startup
                    appModel.wireDetector(roomState: roomState,
                                          cameraManager: cameraManager)
                }
        }
        .windowStyle(.plain)

        // RoomMapper's mesh + YOLO immersive space
        ImmersiveSpace(id: "HybridSpace") {
            ImmersiveView(meshManager: meshManager,
                          roomState:   roomState,
                          cameraManager: cameraManager)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)

        // VIP scan / change-detection immersive space
        ImmersiveSpace(id: appModel.immersiveSpaceID) {
            SpatialTrackingView()
                .environment(appModel)
        }
        .immersionStyle(selection: .constant(.full), in: .full)
    }
}
