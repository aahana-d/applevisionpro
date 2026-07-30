
import SwiftUI

struct SpatialTrackingContentView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openImmersiveSpace) var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) var dismissImmersiveSpace

    @State private var showRescanMasterConfirm  = false
    @State private var showRescanCompareConfirm = false
    @State private var showRunDetectionConfirm  = false
    @State private var showDetectionResults     = false
    @State private var isRunningDetection       = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 30) {

                // ── Header ────────────────────────────────────────────────────
                VStack(spacing: 10) {
                    Image(systemName: "map.fill")
                        .font(.system(size: 80)).foregroundStyle(.blue)
                    Text("Spatial Inventory Tracker")
                        .font(.extraLargeTitle).fontWeight(.bold)
                    Text("VIP").font(.title).foregroundStyle(.secondary)
                }
                .padding(.top)

                // ── Primary Actions ───────────────────────────────────────────
                VStack(spacing: 16) {

                    // 1 · Scan Master
                    Button(action: handleMasterScanTap) {
                        Label(hasMaster ? "Re-Scan Master Mesh" : "Scan Master Mesh",
                              systemImage: hasMaster ? "arrow.clockwise.circle.fill" : "camera.viewfinder")
                            .font(.title2).padding().frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(.blue)
                    .disabled(appModel.immersiveSpaceState != .closed)

                    // 2 · Scan Comparison
                    Button(action: handleCompareScanTap) {
                        Label(hasCompare ? "Re-Scan Comparison Mesh" : "Scan Comparison Mesh",
                              systemImage: hasCompare ? "arrow.clockwise.circle" : "camera.fill")
                            .font(.title2).padding().frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(.orange)
                    .disabled(!hasMaster || appModel.immersiveSpaceState != .closed)

                    // 3 · Run Change Detection
                    Button(action: handleRunDetectionTap) {
                        if isRunningDetection {
                            HStack {
                                ProgressView().scaleEffect(0.8)
                                Text("Analysing…").padding(.leading, 4)
                            }
                            .font(.title2).padding().frame(maxWidth: .infinity)
                        } else {
                            Label("Run Change Detection",
                                  systemImage: "arrow.triangle.2.circlepath")
                                .font(.title2).padding().frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent).tint(.green)
                    .disabled(!hasMaster || !hasCompare ||
                              appModel.immersiveSpaceState != .closed || isRunningDetection)

                    // View tracked objects
                    NavigationLink(destination: TrackedObjectsListView(
                        persistenceManager: appModel.persistenceManager)) {
                        Label("View Tracked Objects (\(appModel.persistenceManager.trackedObjects.count))",
                              systemImage: "list.bullet.rectangle")
                            .font(.title3).padding().frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(appModel.persistenceManager.trackedObjects.isEmpty)
                }

                // ── Status Card ───────────────────────────────────────────────
                VStack(alignment: .leading, spacing: 16) {
                    Text("System Status").font(.headline)

                    StatusRow(icon: "cube.transparent", title: "Master Mesh",
                              status: hasMaster ? masterScanDate : "Not Captured",
                              color: hasMaster ? .green : .orange)

                    StatusRow(icon: "camera.fill", title: "Compare Mesh",
                              status: hasCompare ? compareScanDate
                                               : (hasMaster ? "Not Captured" : "Waiting for Master"),
                              color: hasCompare ? .green : (hasMaster ? .orange : .secondary))

                    StatusRow(icon: "cpu", title: "YOLO Detector",
                              status: appModel.objectDetector.isRunning
                                        ? "\(appModel.objectDetector.detections.count) detections"
                                        : "Inactive (starts in immersive mode)",
                              color: appModel.objectDetector.isRunning ? .green : .secondary)

                    StatusRow(icon: "mappin.and.ellipse", title: "Tracked Objects",
                              status: "\(appModel.persistenceManager.trackedObjects.count) items",
                              color: .blue)
                }
                .padding()
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                Spacer()
            }
            .padding()
            .navigationTitle("Spatial Tracking")

            // ── Confirmation dialogs ──────────────────────────────────────────
            .confirmationDialog("Re-Scan Master Mesh?",
                                isPresented: $showRescanMasterConfirm,
                                titleVisibility: .visible) {
                Button("Delete & Re-Scan", role: .destructive) {
                    appModel.persistenceManager.deleteMasterMesh()
                    appModel.persistenceManager.deleteCompareMesh()
                    openScan(mode: .captureMaster)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes the existing master mesh and any comparison mesh. Are you sure?")
            }

            .confirmationDialog("Re-Scan Comparison Mesh?",
                                isPresented: $showRescanCompareConfirm,
                                titleVisibility: .visible) {
                Button("Delete & Re-Scan", role: .destructive) {
                    appModel.persistenceManager.deleteCompareMesh()
                    openScan(mode: .captureCompare)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes the existing comparison mesh and starts a fresh scan.")
            }

            .confirmationDialog("Run Change Detection?",
                                isPresented: $showRunDetectionConfirm,
                                titleVisibility: .visible) {
                Button("Run Now") { runChangeDetection() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Compare the comparison mesh against the master mesh using ICP alignment.")
            }

            // ── Detection Results sheet ───────────────────────────────────────
            .sheet(isPresented: $showDetectionResults) {
                ChangeDetectionResultsView(
                    changeDetection: appModel.changeDetection,
                    onDismiss: { showDetectionResults = false })
            }

            .task { await appModel.persistenceManager.startTracking() }
        }
    }

    // MARK: - Computed helpers

    private var hasMaster:  Bool { appModel.persistenceManager.hasMasterMesh() }
    private var hasCompare: Bool { appModel.persistenceManager.hasCompareMesh() }

    private var masterScanDate: String {
        appModel.persistenceManager.loadMasterMesh()
            .map { "Saved \($0.metadata.scanDate.formatted(date: .abbreviated, time: .shortened))" }
            ?? "Saved"
    }
    private var compareScanDate: String {
        appModel.persistenceManager.loadCompareMesh()
            .map { "Saved \($0.metadata.scanDate.formatted(date: .abbreviated, time: .shortened))" }
            ?? "Saved"
    }

    // MARK: - Button handlers

    private func handleMasterScanTap() {
        if hasMaster { showRescanMasterConfirm  = true } else { openScan(mode: .captureMaster) }
    }
    private func handleCompareScanTap() {
        if hasCompare { showRescanCompareConfirm = true } else { openScan(mode: .captureCompare) }
    }
    private func handleRunDetectionTap() { showRunDetectionConfirm = true }

    // MARK: - Immersive space

    private func openScan(mode: ScanMode) {
        appModel.pendingScanMode = mode
        Task {
            appModel.immersiveSpaceState = .inTransition
            switch await openImmersiveSpace(id: appModel.immersiveSpaceID) {
            case .opened: appModel.immersiveSpaceState = .open
            default:
                appModel.immersiveSpaceState = .closed
                appModel.pendingScanMode     = .idle
            }
        }
    }

    // MARK: - Change Detection (2D, no immersive space)

    private func runChangeDetection() {
        isRunningDetection = true
        Task {
            // Load both meshes off the main thread
            async let masterTask  = appModel.persistenceManager.loadMasterMeshAsync()
            async let compareTask = appModel.persistenceManager.loadCompareMeshAsync()

            guard let master  = await masterTask,
                  let compare = await compareTask else {
                isRunningDetection = false
                return
            }

            let compareVertices = compare.vertices.map { $0.position }
            // Pass latest YOLO detections for named-object enrichment
            let yolo = appModel.objectDetector.detections

            _ = await appModel.changeDetection.detectMeshChanges(
                masterMesh:      master,
                currentVertices: compareVertices,
                yoloDetections:  yolo)

            isRunningDetection  = false
            showDetectionResults = true
        }
    }
}

// MARK: - Supporting Views

struct StatusRow: View {
    let icon: String; let title: String; let status: String; let color: Color
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title2).foregroundStyle(color).frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(status).font(.headline)
            }
            Spacer()
        }
    }
}

struct FeatureRow: View {
    let icon: String; let title: String; let description: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(.blue).frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(description).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

#Preview {
    SpatialTrackingContentView().environment(AppModel())
}
