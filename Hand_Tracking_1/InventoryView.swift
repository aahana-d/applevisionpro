import SwiftUI

struct InventoryView: View {
    @Environment(\.dismiss) var dismiss
    
    @State private var isScanning = false
    @State private var detectedObjects: [DetectedObject] = []
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                // Header
                VStack(spacing: 8) {
                    Image(systemName: "cube.transparent.fill")
                        .font(.system(size: 60))
                        .foregroundStyle(.blue)
                    
                    Text("Spatial Inventory")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                    
                    Text("Wang 2500 Lab Equipment Tracker")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top)
                
                // Status
                if isScanning {
                    VStack(spacing: 12) {
                        ProgressView()
                            .scaleEffect(1.5)
                        Text("Scanning for objects...")
                            .font(.headline)
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(.blue.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                
                // Action Buttons
                VStack(spacing: 16) {
                    Button(action: {
                        runYOLOScan()
                    }) {
                        Label("Run YOLO Object Detection", systemImage: "viewfinder")
                            .font(.title3)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isScanning)
                    
                    Button(action: {
                        clearDetections()
                    }) {
                        Label("Clear Detections", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .buttonStyle(.bordered)
                    .disabled(detectedObjects.isEmpty)
                }
                
                // Detected Objects List
                if !detectedObjects.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Detected Objects (\(detectedObjects.count))")
                            .font(.headline)
                        
                        ScrollView {
                            VStack(spacing: 8) {
                                ForEach(detectedObjects) { object in
                                    ObjectRow(object: object)
                                }
                            }
                        }
                        .frame(maxHeight: 200)
                    }
                    .padding()
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                
                Spacer()
                
                // Info Box
                VStack(alignment: .leading, spacing: 8) {
                    Label("Coming Soon", systemImage: "sparkles")
                        .font(.headline)
                    
                    Text("• YOLOv8 real-time object detection")
                    Text("• COCO/ADE20K dataset integration")
                    Text("• Persistent 3D object labels")
                    Text("• Lab equipment inventory tracking")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                
                // Close Button
                Button("Close") {
                    dismiss()
                }
                .font(.headline)
                .padding(.bottom)
            }
            .padding()
            .frame(width: 500, height: 700)
        }
    }
    
    // MARK: - Actions
    
    private func runYOLOScan() {
        isScanning = true
        
        // Simulate YOLO detection (placeholder for future implementation)
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000) // 2 seconds
            
            // Mock detected objects
            detectedObjects = [
                DetectedObject(name: "Microscope", confidence: 0.92, position: "Table A"),
                DetectedObject(name: "Beaker", confidence: 0.87, position: "Shelf 2"),
                DetectedObject(name: "Computer", confidence: 0.95, position: "Desk 1")
            ]
            
            isScanning = false
        }
    }
    
    private func clearDetections() {
        detectedObjects.removeAll()
    }
}

// MARK: - Supporting Types

struct DetectedObject: Identifiable {
    let id = UUID()
    let name: String
    let confidence: Double
    let position: String
}

struct ObjectRow: View {
    let object: DetectedObject
    
    var body: some View {
        HStack {
            Image(systemName: "cube.fill")
                .foregroundStyle(.blue)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(object.name)
                    .font(.headline)
                
                HStack(spacing: 12) {
                    Label("\(Int(object.confidence * 100))%", systemImage: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(.green)
                    
                    Label(object.position, systemImage: "location.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            Spacer()
        }
        .padding()
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

#Preview {
    InventoryView()
}
