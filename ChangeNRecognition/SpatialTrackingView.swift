import SwiftUI
import RealityKit
import ARKit

struct SpatialTrackingView: View {
    @State private var meshManager = EnhancedMeshManager()
    @State private var persistenceManager = PersistenceManager()
    @State private var changeDetection = ChangeDetectionEngine()
    @State private var audioManager = SpatialAudioManager()

    // NEW: Object detection manager — replaces mockDetections: [DetectedObject] = []
    @State private var objectDetection = ObjectDetectionManager()

    // NEW: Change history manager — records every scan result to disk
    @State private var historyManager = ChangeHistoryManager()

    @State private var showControlPanel = true
    @State private var showMasterMeshCapture = false
    @State private var showChangeDetectionResults = false
    @State private var showChangeHistory = false

    // Timer that triggers a Vision detection pass every 2 seconds while scanning
    @State private var detectionTimer: Timer?

    var body: some View {
        ZStack {
            RealityView { content in
                content.add(meshManager.rootEntity)
            } update: { content in
                for entity in content.entities where entity.name == "displacement_marker" {
                    content.remove(entity)
                }
                for displaced in changeDetection.displacedObjects {
                    let marker = createDisplacementMarker(for: displaced)
                    marker.name = "displacement_marker"
                    content.add(marker)
                }
            }
            .onDisappear {
                stopDetectionTimer()
                meshManager.stopSession()
                persistenceManager.stopTracking()
                audioManager.stop()
            }

            if showControlPanel {
                VStack {
                    Spacer()
                    MainControlPanel(
                        meshManager: meshManager,
                        persistenceManager: persistenceManager,
                        changeDetection: changeDetection,
                        objectDetection: objectDetection,
                        historyManager: historyManager,
                        onCaptureMaster: { showMasterMeshCapture = true },
                        onRunChangeDetection: { runChangeDetection() },
                        onShowHistory: { showChangeHistory = true },
                        onTogglePanel: { showControlPanel.toggle() }
                    )
                    .padding(.bottom, 50)
                }
            }

            VStack {
                HStack {
                    Spacer()
                    Button(action: { showControlPanel.toggle() }) {
                        Image(systemName: showControlPanel ? "eye.slash.fill" : "eye.fill")
                            .font(.title2)
                            .padding()
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }
                    .padding()
                }
                Spacer()
            }
        }
        .task {
            await meshManager.startSession()
            await persistenceManager.startTracking()
            changeDetection.setAudioManager(audioManager)

            // Wire ObjectDetectionManager to share the same ARKit session as the mesh
            // manager so both run under one set of authorisation dialogs.
            objectDetection.configure(
                session: meshManager.arKitSession,
                reconstruction: meshManager.sceneReconstructionProvider
            )

            startDetectionTimer()
        }
        .task {
            // Head-position polling for spatial audio listener updates
            let worldTracking = WorldTrackingProvider()
            let session = ARKitSession()
            do {
                try await session.run([worldTracking])
            } catch {
                print("Head-position tracking failed to start: \(error)")
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if let anchor = worldTracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) {
                    let col = anchor.originFromAnchorTransform.columns.3
                    audioManager.updateListenerPosition(SIMD3<Float>(col.x, col.y, col.z))
                }
            }
        }
        .sheet(isPresented: $showMasterMeshCapture) {
            MasterMeshCaptureView(
                meshManager: meshManager,
                persistenceManager: persistenceManager
            )
        }
        .sheet(isPresented: $showChangeDetectionResults) {
            ChangeDetectionResultsView(
                changeDetection: changeDetection,
                onDismiss: { showChangeDetectionResults = false }
            )
        }
        .sheet(isPresented: $showChangeHistory) {
            ChangeHistoryView(historyManager: historyManager)
        }
    }

    //Periodic Object Detection

    /// Fires a Vision detection pass every 2 seconds while the ARKit session is active.
    /// Results land in objectDetection.currentDetections and are picked up by
    /// runChangeDetection() when the user triggers a scan.
    private func startDetectionTimer() {
        detectionTimer?.invalidate()
        detectionTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
            Task { @MainActor in
                guard meshManager.isSessionActive,
                      let frame = meshManager.latestCameraFrame else { return }
                await objectDetection.detectObjects(
                    in: frame.pixelBuffer,
                    cameraTransform: frame.transform,
                    frameSize: CGSize(
                        width: CVPixelBufferGetWidth(frame.pixelBuffer),
                        height: CVPixelBufferGetHeight(frame.pixelBuffer)
                    )
                )
            }
        }
    }

    private func stopDetectionTimer() {
        detectionTimer?.invalidate()
        detectionTimer = nil
    }

    //Change Detection

    private func runChangeDetection() {
        guard let masterMesh = persistenceManager.loadMasterMesh() else {
            print("No master mesh found - capture one first")
            return
        }

        Task {
            let report = await changeDetection.detectMeshChanges(
                masterMesh: masterMesh,
                currentMeshEntities: meshManager.meshEntities
            )

            // Use live Vision detections rather than the old empty mock list
            let liveDetections = objectDetection.currentDetections

            changeDetection.detectDisplacedObjects(
                masterObjects: persistenceManager.trackedObjects,
                currentDetections: liveDetections
            )

            changeDetection.detectPoseChanges(
                masterObjects: persistenceManager.trackedObjects,
                currentDetections: liveDetections
            )

            // Record this scan to persistent history
            historyManager.record(
                report: report,
                displacedObjects: changeDetection.displacedObjects,
                poseChanges: changeDetection.poseChanges,
                roomName: masterMesh.metadata.roomName
            )

            print("Change Detection Complete:")
            print("   Mesh Changes: \(report.changePercentage)%")
            print("   Live Detections Used: \(liveDetections.count)")
            print("   Displaced Objects: \(changeDetection.displacedObjects.count)")
            print("   Pose Changes: \(changeDetection.poseChanges.count)")
            print("   History Entries: \(historyManager.entries.count)")

            showChangeDetectionResults = true
        }
    }

    // Displacement Marker Creation

    private func createDisplacementMarker(for displaced: DisplacedObject) -> Entity {
        let markerEntity = Entity()
        let originalMarker = ModelEntity(
            mesh: .generateSphere(radius: 0.05),
            materials: [SimpleMaterial(color: .red.withAlphaComponent(0.5), isMetallic: false)]
        )
        originalMarker.transform = Transform(translation: displaced.originalObject.position)
        markerEntity.addChild(originalMarker)

        if let currentPos = displaced.currentPosition {
            let arrow = createArrow(
                from: displaced.originalObject.position,
                to: currentPos,
                color: displaced.severity.uiColor
            )
            markerEntity.addChild(arrow)
        }
        return markerEntity
    }

    private func createArrow(from start: SIMD3<Float>,
                              to end: SIMD3<Float>,
                              color: UIColor) -> Entity {
        let arrowEntity = Entity()
        let distance = simd_distance(start, end)
        let shaft = ModelEntity(
            mesh: .generateCylinder(height: distance, radius: 0.01),
            materials: [SimpleMaterial(color: color, isMetallic: false)]
        )
        shaft.position = (start + end) / 2
        arrowEntity.addChild(shaft)
        return arrowEntity
    }
}

// Main Control Panel

struct MainControlPanel: View {
    @Bindable var meshManager: EnhancedMeshManager
    let persistenceManager: PersistenceManager
    let changeDetection: ChangeDetectionEngine
    let objectDetection: ObjectDetectionManager
    let historyManager: ChangeHistoryManager

    let onCaptureMaster: () -> Void
    let onRunChangeDetection: () -> Void
    let onShowHistory: () -> Void
    let onTogglePanel: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Spatial Tracking Controls")
                    .font(.title3)
                    .fontWeight(.semibold)
                Spacer()
                HStack(spacing: 6) {
                    Circle()
                        .fill(meshManager.isSessionActive ? .green : .red)
                        .frame(width: 10, height: 10)
                    Text(meshManager.isSessionActive ? "Scanning" : "Inactive")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack(spacing: 12) {
                Button(action: { Task { await meshManager.toggleSession() } }) {
                    Label(
                        meshManager.isSessionActive ? "Stop" : "Start",
                        systemImage: meshManager.isSessionActive ? "stop.circle.fill" : "play.circle.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(meshManager.isSessionActive ? .red : .green)

                Button(action: { meshManager.showWireframe.toggle() }) {
                    Label(
                        meshManager.showWireframe ? "Wireframe" : "Solid",
                        systemImage: "cube.transparent"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            VStack(spacing: 12) {
                Text("Change Detection")
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 12) {
                    Button(action: onCaptureMaster) {
                        Label("Capture Master", systemImage: "camera.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.blue)

                    Button(action: onRunChangeDetection) {
                        Label("Run Detection", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .disabled(!persistenceManager.hasMasterMesh())
                }

                // History button with live entry count badge
                Button(action: onShowHistory) {
                    HStack {
                        Label("Scan History", systemImage: "clock.arrow.circlepath")
                        Spacer()
                        if historyManager.entries.count > 0 {
                            Text("\(historyManager.entries.count)")
                                .font(.caption)
                                .fontWeight(.bold)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.blue.opacity(0.2))
                                .clipShape(Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.purple)
            }

            // Live detection status row
            if meshManager.isSessionActive {
                HStack(spacing: 8) {
                    Circle()
                        .fill(objectDetection.isDetecting ? .yellow : .green)
                        .frame(width: 8, height: 8)
                    Text(objectDetection.isDetecting
                         ? "Running detection..."
                         : "Objects in view: \(objectDetection.currentDetections.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if meshManager.isSessionActive {
                let stats = meshManager.getMeshStatistics()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Statistics:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 16) {
                        StatBadge(value: "\(stats.count)", label: "Meshes")
                        StatBadge(value: "\(stats.totalVertices)", label: "Vertices")
                        StatBadge(value: "\(stats.totalFaces)", label: "Faces")
                    }
                }
            }
        }
        .padding()
        .frame(width: 500)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}

struct StatBadge: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    SpatialTrackingView()
}
