import SwiftUI
import RealityKit

struct SpatialTrackingView: View {
    @State private var meshManager = EnhancedMeshManager()
    @State private var persistenceManager = PersistenceManager()
    @State private var changeDetection = ChangeDetectionEngine()
    @State provate var audioManager = SpatialAudioManager()
    
    @State private var showControlPanel = true
    @State private var showMasterMeshCapture = false
    @State private var showChangeDetectionResults = false
    @State private var showObjectMarker = false
    
    var body: some View {
        ZStack {
            // Reality View for 3D Content
            RealityView { content in
    content.add(meshManager.rootEntity)
} update: { content in
    // Remove old markers
    content.entities
        .filter { $0.name == "displacement_marker" }
        .forEach { content.remove($0) }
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
            changeDetection.setAudioManager(audioManager)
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
            
            // Also check for displaced objects
            let mockDetections: [DetectedObject] = [] // Would come from YOLO in future
            let displaced = changeDetection.detectDisplacedObjects(
                masterObjects: persistenceManager.trackedObjects,
                currentDetections: mockDetections
            )

            let poseChanges = changeDetection.detectPoseChanges(
                masterObjects: persistenceManager.trackedObjects,
                currentDetections: mockDetections
            )

            print("Change Detection Complete:")
            print("   Mesh Changes: \(report.changePercentage)%")
            print("   Displaced Objects: \(displaced.count)")
            
            // Show results
            showChangeDetectionResults = true
        }
    }
    
    
    private func createDisplacementMarker(for displaced: DisplacedObject) -> Entity {
        let markerEntity = Entity()
        
        // Create pulsing red sphere at original location
        let originalMarker = ModelEntity(
            mesh: .generateSphere(radius: 0.05),
            materials: [SimpleMaterial(color: .red.withAlphaComponent(0.5), isMetallic: false)]
        )
        
        let transform = Transform(translation: displaced.originalObject.position)
        originalMarker.transform = transform
        
        markerEntity.addChild(originalMarker)
        
        // If current position exists, show arrow
        if let currentPos = displaced.currentPosition {
            let arrow = createArrow(
                from: displaced.originalObject.position,
                to: currentPos,
                color: displaced.severity.color
            )
            markerEntity.addChild(arrow)
        }
        
        return markerEntity
    }
    
    private func createArrow(
        from start: SIMD3<Float>,
        to end: SIMD3<Float>,
        color: String
    ) -> Entity {
        // Simplified arrow - in production, use proper 3D arrow model
        let arrowEntity = Entity()
        
        let direction = normalize(end - start)
        let distance = simd_distance(start, end)
        
        // Create cylinder for arrow shaft
        let shaft = ModelEntity(
            mesh: .generateCylinder(height: distance, radius: 0.01),
            materials: [SimpleMaterial(color: .yellow, isMetallic: false)]
        )
        
        // Position and orient
        let midpoint = (start + end) / 2
        shaft.position = midpoint
        
        arrowEntity.addChild(shaft)
        
        return arrowEntity
    }
}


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
