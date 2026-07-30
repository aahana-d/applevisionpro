// ImmersiveView.swift
// RoomMapper — MODIFIED for merged app
//
// Change: accepts an injected CameraManager instead of creating its own,
// so the camera feed is never duplicated across the two apps.

import SwiftUI
import RealityKit
import ARKit

struct ImmersiveView: View {
    @Bindable var meshManager:   MeshManager
    var roomState:               RoomState
    var cameraManager:           CameraManager     // injected from app root

    @State private var detector        = ObjectDetector()
    @State private var spatialManager  = DetectionSpatialManager()
    @State private var coordinator:    HybridDetectionCoordinator? = nil

    private let inferenceEveryNFrames = 5

    var body: some View {
        RealityView { content in
            content.add(meshManager.rootEntity)
        }
        .onChange(of: cameraManager.frameCount) { _, count in
            guard count % inferenceEveryNFrames == 0,
                  let frame = cameraManager.latestFrame else { return }
            detector.detect(pixelBuffer: frame)
        }
        .onChange(of: detector.detections) { _, _ in
            coordinator?.processDetections()
        }
        .task {
            await ARProvider.shared.start()
            meshManager.startProcessingMeshes()
            await spatialManager.startSession()
            coordinator = HybridDetectionCoordinator(
                meshManager:    meshManager,
                detector:       detector,
                spatialManager: spatialManager,
                roomState:      roomState
            )
            await cameraManager.startSession()
        }
        .onDisappear {
            meshManager.stopProcessingMeshes()
            cameraManager.stopSession()
            spatialManager.stopSession()
        }
    }
}
