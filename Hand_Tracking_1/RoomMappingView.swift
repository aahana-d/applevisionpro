import SwiftUI
import RealityKit

struct RoomMappingView: View {
    @State private var meshManager = MeshManager()
    @State private var gestureManager = HandGestureManager()
    
    @State private var showInventoryPage = false
    @State private var showDeleteConfirmation = false
    @State private var showControlPanel = true
    
    var body: some View {
        ZStack {
            // Reality View for 3D Content
            RealityView { content in
                content.add(meshManager.rootEntity)
            }
            .task {
                // Start both tracking systems
                await gestureManager.startTracking()
            }
            .onDisappear {
                // Clean up when view disappears
                meshManager.stopSession()
                gestureManager.stopTracking()
            }
            
            // Overlay Control Panel
            if showControlPanel {
                VStack {
                    Spacer()
                    
                    ControlPanel(
                        meshManager: meshManager,
                        onTogglePanel: { showControlPanel.toggle() }
                    )
                    .padding(.bottom, 50)
                }
            }
            
            // Toggle Panel Button (always visible)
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
        // MARK: - Gesture Handlers
        
        // GESTURE 1: Heart Gesture - Start/Stop Mesh Scanning
        .onChange(of: gestureManager.isHeartGestureDetected) { _, detected in
            if detected {
                Task {
                    await meshManager.toggleSession()
                }
            }
        }
        
        // GESTURE 2: Palm Up - Open Inventory Page
        .onChange(of: gestureManager.isPalmUpDetected) { _, detected in
            if detected {
                showInventoryPage = true
            }
        }
        
        // GESTURE 3: Pinch and Hold - Delete Mesh (with confirmation)
        .onChange(of: gestureManager.isDeleteGestureDetected) { _, detected in
            if detected {
                showDeleteConfirmation = true
            }
        }
        
        // MARK: - Sheets and Alerts
        
        // Inventory Page Sheet
        .sheet(isPresented: $showInventoryPage) {
            InventoryView()
        }
        
        // Delete Confirmation Alert
        .alert("Delete Mesh?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                meshManager.deleteMesh()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will clear the current 3D scan of Wang 2500 lab. This action cannot be undone.")
        }
    }
}

// MARK: - Control Panel

struct ControlPanel: View {
    @Bindable var meshManager: MeshManager
    let onTogglePanel: () -> Void
    
    var body: some View {
        VStack(spacing: 16) {
            // Title
            HStack {
                Text("Mesh Controls")
                    .font(.title3)
                    .fontWeight(.semibold)
                
                Spacer()
                
                // Session Status Indicator
                HStack(spacing: 6) {
                    Circle()
                        .fill(meshManager.isSessionActive ? .green : .red)
                        .frame(width: 10, height: 10)
                    Text(meshManager.isSessionActive ? "Active" : "Inactive")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            Divider()
            
            // Main Controls
            HStack(spacing: 12) {
                // Start/Stop Button
                Button(action: {
                    Task {
                        await meshManager.toggleSession()
                    }
                }) {
                    Label(
                        meshManager.isSessionActive ? "Stop" : "Start",
                        systemImage: meshManager.isSessionActive ? "stop.circle.fill" : "play.circle.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(meshManager.isSessionActive ? .red : .green)
                
                // Toggle Wireframe
                Button(action: {
                    meshManager.showWireframe.toggle()
                }) {
                    Label(
                        meshManager.showWireframe ? "Wireframe" : "Solid",
                        systemImage: meshManager.showWireframe ? "square.grid.3x3" : "cube.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            
            // Gesture Guide
            VStack(alignment: .leading, spacing: 8) {
                Text("Quick Gestures:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                
                HStack(spacing: 16) {
                    GestureHint(emoji: "❤️", hint: "Toggle")
                    GestureHint(emoji: "🖐️", hint: "Inventory")
                    GestureHint(emoji: "🗑️", hint: "Delete")
                }
            }
        }
        .padding()
        .frame(width: 400)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}

struct GestureHint: View {
    let emoji: String
    let hint: String
    
    var body: some View {
        VStack(spacing: 4) {
            Text(emoji)
                .font(.title2)
            Text(hint)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    RoomMappingView()
}
