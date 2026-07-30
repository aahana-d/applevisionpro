import SwiftUI

struct SpatialTrackingContentView: View {
    @Environment(\.openImmersiveSpace) var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) var dismissImmersiveSpace

    @State private var isImmersiveSpaceShown = false
    @State private var persistenceManager = PersistenceManager()
    @State private var historyManager = ChangeHistoryManager()

    var body: some View {
        NavigationStack {
            VStack(spacing: 30) {

                // Header
                VStack(spacing: 10) {
                    Image(systemName: "map.fill")
                        .font(.system(size: 60))
                        .foregroundStyle(.blue)

                    Text("Wang 2500 Lab")
                        .font(.extraLargeTitle)
                        .fontWeight(.bold)

                    Text("Spatial Object Tracker")
                        .font(.title)
                        .foregroundStyle(.secondary)
                }
                .padding(.top)

                // Main Action Buttons
                VStack(spacing: 16) {
                    Button(action: {
                        Task {
                            if isImmersiveSpaceShown {
                                await dismissImmersiveSpace()
                                isImmersiveSpaceShown = false
                            } else {
                                await openImmersiveSpace(id: "SpatialTrackingSpace")
                                isImmersiveSpaceShown = true
                            }
                        }
                    }) {
                        Label(
                            isImmersiveSpaceShown ? "Exit Tracking Mode" : "Start Spatial Tracking",
                            systemImage: isImmersiveSpaceShown ? "xmark.circle.fill" : "location.viewfinder"
                        )
                        .font(.title2)
                        .padding()
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isImmersiveSpaceShown ? .red : .blue)

                    NavigationLink(destination: TrackedObjectsListView(persistenceManager: persistenceManager)) {
                        Label("View Tracked Objects (\(persistenceManager.trackedObjects.count))",
                              systemImage: "list.bullet.rectangle")
                            .font(.title3)
                            .padding()
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(persistenceManager.trackedObjects.isEmpty)

                    // NEW: Scan history navigation link
                    NavigationLink(destination: ChangeHistoryView(historyManager: historyManager)) {
                        HStack {
                            Label("Scan History", systemImage: "clock.arrow.circlepath")
                                .font(.title3)
                            Spacer()
                            if historyManager.entries.count > 0 {
                                Text("\(historyManager.entries.count) scans")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding()
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.purple)
                }

                // Status Card
                VStack(alignment: .leading, spacing: 16) {
                    Text("System Status")
                        .font(.headline)

                    StatusRow(
                        icon: "cube.transparent",
                        title: "Master Mesh",
                        status: persistenceManager.hasMasterMesh() ? "Saved" : "Not Captured",
                        color: persistenceManager.hasMasterMesh() ? .green : .orange
                    )

                    StatusRow(
                        icon: "mappin.and.ellipse",
                        title: "Tracked Objects",
                        status: "\(persistenceManager.trackedObjects.count) items",
                        color: .blue
                    )

                    // NEW: History status row
                    StatusRow(
                        icon: "clock.arrow.circlepath",
                        title: "Scan History",
                        status: historyManager.entries.isEmpty
                            ? "No scans yet"
                            : "\(historyManager.entries.count) recorded",
                        color: historyManager.entries.isEmpty ? .secondary : .purple
                    )

                    // NEW: Trend warning if recent scans show increasing change
                    if historyManager.isTrendingWorse() {
                        StatusRow(
                            icon: "arrow.up.right.circle.fill",
                            title: "Trend Alert",
                            status: "Change rate increasing",
                            color: .red
                        )
                    }
                }
                .padding()
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                // Features Overview
                VStack(alignment: .leading, spacing: 12) {
                    Text("Features:")
                        .font(.headline)

                    FeatureRow(icon: "arrow.triangle.2.circlepath",
                               title: "Change Detection",
                               description: "Compare current room to master scan")
                    FeatureRow(icon: "location.fill.viewfinder",
                               title: "Object Tracking",
                               description: "Persistent spatial anchors")
                    FeatureRow(icon: "exclamationmark.triangle",
                               title: "Displacement Alerts",
                               description: "Detect moved equipment")
                    FeatureRow(icon: "waveform.path.ecg",
                               title: "Mesh Entropy Engine",
                               description: "Vertex-level comparison")
                    // NEW feature rows
                    FeatureRow(icon: "eye.fill",
                               title: "Live Object Recognition",
                               description: "Vision framework detects objects in real time")
                    FeatureRow(icon: "clock.arrow.circlepath",
                               title: "Scan History Log",
                               description: "Every scan saved to disk with trend analysis")
                }
                .padding()
                .background(.thinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                Spacer()
            }
            .padding()
            .navigationTitle("Spatial Tracking")
            .task {
                await persistenceManager.startTracking()
            }
        }
    }
}

// Supporting Views

struct StatusRow: View {
    let icon: String
    let title: String
    let status: String
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(status)
                    .font(.headline)
            }

            Spacer()
        }
    }
}

struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.blue)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#Preview {
    SpatialTrackingContentView()
}
