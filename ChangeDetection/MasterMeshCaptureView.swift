import SwiftUI

struct MasterMeshCaptureView: View {
    @Environment(\.dismiss) var dismiss
    
    let meshManager: EnhancedMeshManager
    let persistenceManager: PersistenceManager
    
    @State private var roomName = "Wang 2500"
    @State private var isCapturing = false
    @State private var captureSuccess = false
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 30) {
                // Header
                VStack(spacing: 12) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 60))
                        .foregroundStyle(.blue)
                    
                    Text("Capture Master Scan")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                    
                    Text("This will create a baseline reference for change detection")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                
                // Room Name Input
                VStack(alignment: .leading, spacing: 8) {
                    Text("Room Name")
                        .font(.headline)
                    
                    TextField("Enter room name", text: $roomName)
                        .textFieldStyle(.roundedBorder)
                        .font(.title3)
                }
                .padding()
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                
                // Instructions
                if !captureSuccess {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Before Capturing:")
                            .font(.headline)
                        
                        InstructionRow(number: 1, text: "Ensure all equipment is in standard position")
                        InstructionRow(number: 2, text: "Complete a full room scan (walk around slowly)")
                        InstructionRow(number: 3, text: "Wait for mesh to stabilize (~30 seconds)")
                        InstructionRow(number: 4, text: "Verify mesh covers all important areas")
                    }
                    .padding()
                    .background(.thinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                
                // Current Mesh Stats
                let stats = meshManager.getMeshStatistics()
                VStack(spacing: 12) {
                    Text("Current Scan Quality")
                        .font(.headline)
                    
                    HStack(spacing: 20) {
                        QualityBadge(
                            value: "\(stats.count)",
                            label: "Mesh Sections",
                            isGood: stats.count > 5
                        )
                        
                        QualityBadge(
                            value: "\(stats.totalVertices)",
                            label: "Vertices",
                            isGood: stats.totalVertices > 1000
                        )
                        
                        QualityBadge(
                            value: "\(stats.totalFaces)",
                            label: "Faces",
                            isGood: stats.totalFaces > 500
                        )
                    }
                }
                .padding()
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                
                Spacer()
                
                // Capture Status
                if isCapturing {
                    VStack(spacing: 12) {
                        ProgressView()
                            .scaleEffect(1.5)
                        Text("Capturing master mesh...")
                            .font(.headline)
                    }
                    .padding()
                }
                
                if captureSuccess {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 60))
                            .foregroundStyle(.green)
                        
                        Text("Master Mesh Captured!")
                            .font(.title2)
                            .fontWeight(.bold)
                        
                        Text("You can now run change detection to compare future scans")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                }
                
                // Actions
                HStack(spacing: 16) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    
                    if !captureSuccess {
                        Button(action: captureMasterMesh) {
                            Label("Capture Now", systemImage: "camera.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                        .disabled(isCapturing || roomName.isEmpty || stats.count == 0)
                    } else {
                        Button("Done") {
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom)
            }
            .padding()
            .frame(width: 600, height: 800)
            .navigationTitle("Master Scan Capture")
        }
    }
    
    private func captureMasterMesh() {
        isCapturing = true
        
        Task {
            // Small delay for visual feedback
            try? await Task.sleep(nanoseconds: 500_000_000)
            
            // Capture the mesh
            let masterMesh = meshManager.captureMasterMesh(roomName: roomName)
            
            // Save to persistence
            persistenceManager.saveMasterMesh(masterMesh)
            
            isCapturing = false
            captureSuccess = true
            
            print("Master mesh captured and saved")
        }
    }
}

struct InstructionRow: View {
    let number: Int
    let text: String
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.blue)
                .clipShape(Circle())
            
            Text(text)
                .font(.subheadline)
            
            Spacer()
        }
    }
}

struct QualityBadge: View {
    let value: String
    let label: String
    let isGood: Bool
    
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(value)
                    .font(.title2)
                    .fontWeight(.bold)
                
                Image(systemName: isGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(isGood ? .green : .orange)
            }
            
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    MasterMeshCaptureView(
        meshManager: EnhancedMeshManager(),
        persistenceManager: PersistenceManager()
    )
}
