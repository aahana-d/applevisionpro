import SwiftUI

struct ContentView: View {
    @Environment(\.openImmersiveSpace) var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) var dismissImmersiveSpace
    
    @State private var isImmersiveSpaceShown = false
    
    var body: some View {
        VStack(spacing: 30) {
            // Header
            VStack(spacing: 10) {
                Text("Wang 2500 Lab")
                    .font(.extraLargeTitle)
                    .fontWeight(.bold)
                
                Text("Spatial Room Mapper")
                    .font(.title)
                    .foregroundStyle(.secondary)
            }
            .padding(.top)
            
            // Main Action Button
            Button(action: {
                Task {
                    if isImmersiveSpaceShown {
                        await dismissImmersiveSpace()
                        isImmersiveSpaceShown = false
                    } else {
                        await openImmersiveSpace(id: "RoomMappingSpace")
                        isImmersiveSpaceShown = true
                    }
                }
            }) {
                Label(
                    isImmersiveSpaceShown ? "Exit Mapping Mode" : "Start Room Mapping",
                    systemImage: isImmersiveSpaceShown ? "xmark.circle.fill" : "cube.transparent"
                )
                .font(.title2)
                .padding()
                .frame(minWidth: 300)
            }
            .buttonStyle(.borderedProminent)
            .tint(isImmersiveSpaceShown ? .red : .blue)
            
            // Features List
            VStack(alignment: .leading, spacing: 16) {
                Text("Features:")
                    .font(.headline)
                    .padding(.bottom, 4)
                
                FeatureRow(
                    icon: "cube.transparent",
                    title: "Real-time Mesh Reconstruction",
                    description: "3D scan of Wang 2500 lab space"
                )
                
                FeatureRow(
                    icon: "hand.point.up.left.fill",
                    title: "Hand Gesture Controls",
                    description: "Control with natural hand movements"
                )
                
                FeatureRow(
                    icon: "square.grid.3x3.fill",
                    title: "Spatial Inventory (Coming Soon)",
                    description: "YOLO-powered object detection"
                )
            }
            .padding()
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            
            // Gesture Guide
            VStack(alignment: .leading, spacing: 12) {
                Text("Hand Gestures:")
                    .font(.headline)
                    .padding(.bottom, 4)
                
                GestureGuideRow(
                    emoji: "❤️",
                    gesture: "Heart Gesture",
                    action: "Start/Stop Scanning"
                )
                
                GestureGuideRow(
                    emoji: "🖐️",
                    gesture: "Palm Up",
                    action: "Open Inventory"
                )
                
                GestureGuideRow(
                    emoji: "🗑️",
                    gesture: "Pinch & Hold",
                    action: "Delete Mesh"
                )
            }
            .padding()
            .background(.thinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            
            Spacer()
        }
        .padding()
    }
}

// MARK: - Supporting Views

struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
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

struct GestureGuideRow: View {
    let emoji: String
    let gesture: String
    let action: String
    
    var body: some View {
        HStack(spacing: 12) {
            Text(emoji)
                .font(.title)
                .frame(width: 30)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(gesture)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text(action)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            Spacer()
        }
    }
}

#Preview {
    ContentView()
}
