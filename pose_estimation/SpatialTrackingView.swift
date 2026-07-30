import SwiftUI
import RealityKit
import ARKit

struct SpatialTrackingView: View {
    @State private var meshManager = EnhancedMeshManager()
    @State private var persistenceManager = PersistenceManager()
    @State private var changeDetection = ChangeDetectionEngine()

    // FIX: audioManager was referenced throughout the file but never declared.
    // Adding it as a @State property gives it a stable lifetime tied to this view.
    @State private var audioManager = SpatialAudioManager()

    @State private var showControlPanel = true
    @State private var showMasterMeshCapture = false
    @State private var showChangeDetectionResults = false
    @State private var showObjectMarker = false

    var body: some View {
        ZStack {
            // FIX: Added an `update:` closure to RealityView so displacement markers
            // are refreshed whenever changeDetection.displacedObjects changes.
            // Without it the markers added in `make:` are never updated after first render.
            RealityView { content in
                content.add(meshManager.rootEntity)
            } update: { content in
                // Remove any stale displacement markers from a previous run
                for entity in content.entities where entity.name == "displacement_marker" {
                    content.remove(entity)
                }
                // Re-add current markers
                for displaced in changeDetection.displacedObjects {
                    let marker = createDisplacementMarker(for: displaced)
                    marker.name = "displacement_marker"
                    content.add(marker)
                }
            }
            .onDisappear {
                meshManager.stopSession()
                persistenceManager.stopTracking()
                audioManager.stop()
            }

            // Control Panel Overlay
            if showControlPanel {
                VStack {
                    Spacer()

                    MainControlPanel(
                        meshManager: meshManager,
                        persistenceManager: persistenceManager,
                        changeDetection: changeDetection,
                        onCaptureMaster: { showMasterMeshCapture = true },
                        onRunChangeDetection: { runChangeDetection() },
                        onTogglePanel: { showControlPanel.toggle() }
                    )
                    .padding(.bottom, 50)
                }
            }

            // Toggle Panel Button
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
            // Wire the audio manager into change detection so pings fire automatically
            changeDetection.setAudioManager(audioManager)
        }
        // FIX: Poll the device's head position every 0.5 s and forward it to the audio
        // engine so spatial pings are rendered relative to where the user is standing.
        // Without this all pings originate from world origin (0, 0, 0).
        .task {
            let worldTracking = WorldTrackingProvider()
            let session = ARKitSession()
            do {
                try await session.run([worldTracking])
            } catch {
                print("Head-position tracking failed to start: \(error)")
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000) // 0.5 s
                if let anchor = worldTracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) {
                    let col = anchor.originFromAnchorTransform.columns.3
                    audioManager.updateListenerPosition(SIMD3<Float>(col.x, col.y, col.z))
                }
            }
        }
        // Master Mesh Capture Sheet
        .sheet(isPresented: $showMasterMeshCapture) {
            MasterMeshCaptureView(
                meshManager: meshManager,
                persistenceManager: persistenceManager
            )
        }
        // Change Detection Results Sheet
        .sheet(isPresented: $showChangeDetectionResults) {
            ChangeDetectionResultsView(
                changeDetection: changeDetection,
                onDismiss: { showChangeDetectionResults = false }
            )
        }
    }

    // MARK: - Change Detection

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

            // In a future build this list comes from a YOLO / Vision detection pass.
            // For now it is empty so only mesh-level changes are reported.
            let mockDetections: [DetectedObject] = []

            changeDetection.detectDisplacedObjects(
                masterObjects: persistenceManager.trackedObjects,
                currentDetections: mockDetections
            )

            // FIX: The original code stored the return value in `let poseChanges` which
            // was never read, so the UI never saw pose change results.
            // detectPoseChanges() is @discardableResult and commits to self.poseChanges
            // internally, so we call it for its side-effect only.
            changeDetection.detectPoseChanges(
                masterObjects: persistenceManager.trackedObjects,
                currentDetections: mockDetections
            )

            print("Change Detection Complete:")
            print("   Mesh Changes: \(report.changePercentage)%")
            print("   Displaced Objects: \(changeDetection.displacedObjects.count)")
            print("   Pose Changes: \(changeDetection.poseChanges.count)")

            showChangeDetectionResults = true
        }
    }

    // MARK: - Displacement Marker Creation

    private func createDisplacementMarker(for displaced: DisplacedObject) -> Entity {
        let markerEntity = Entity()

        // Red sphere at the original (expected) position
        let originalMarker = ModelEntity(
            mesh: .generateSphere(radius: 0.05),
            materials: [SimpleMaterial(color: .red.withAlphaComponent(0.5), isMetallic: false)]
        )
        originalMarker.transform = Transform(translation: displaced.originalObject.position)
        markerEntity.addChild(originalMarker)

        // Arrow from original to current position when the object has been found elsewhere
        if let currentPos = displaced.currentPosition {
            // FIX: createArrow previously accepted a String color parameter and passed it
            // to SimpleMaterial, which expects UIColor. Updated to pass UIColor directly
            // via the new DisplacementSeverity.uiColor property.
            let arrow = createArrow(
                from: displaced.originalObject.position,
                to: currentPos,
                color: displaced.severity.uiColor
            )
            markerEntity.addChild(arrow)
        }

        return markerEntity
    }

    private func createArrow(
        from start: SIMD3<Float>,
        to end: SIMD3<Float>,
        color: UIColor           // FIX: was String, now UIColor to match SimpleMaterial API
    ) -> Entity {
        let arrowEntity = Entity()

        let distance = simd_distance(start, end)

        // Cylinder shaft along the displacement vector
        let shaft = ModelEntity(
            mesh: .generateCylinder(height: distance, radius: 0.01),
            materials: [SimpleMaterial(color: color, isMetallic: false)]
        )

        shaft.position = (start + end) / 2
        arrowEntity.addChild(shaft)

        return arrowEntity
    }
}

// MARK: - Main Control Panel

struct MainControlPanel: View {
    @Bindable var meshManager: EnhancedMeshManager
    let persistenceManager: PersistenceManager
    let changeDetection: ChangeDetectionEngine

    let onCaptureMaster: () -> Void
    let onRunChangeDetection: () -> Void
    let onTogglePanel: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            // Title with status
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

            // Primary Actions
            HStack(spacing: 12) {
                Button(action: {
                    Task { await meshManager.toggleSession() }
                }) {
                    Label(
                        meshManager.isSessionActive ? "Stop" : "Start",
                        systemImage: meshManager.isSessionActive ? "stop.circle.fill" : "play.circle.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(meshManager.isSessionActive ? .red : .green)

                Button(action: {
                    meshManager.showWireframe.toggle()
                }) {
                    Label(
                        meshManager.showWireframe ? "Wireframe" : "Solid",
                        systemImage: "cube.transparent"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            // Change Detection Section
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
            }

            // Stats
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
