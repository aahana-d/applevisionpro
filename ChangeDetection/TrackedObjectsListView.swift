import SwiftUI

struct TrackedObjectsListView: View {
    @Bindable var persistenceManager: PersistenceManager
    @State private var showAddObject = false
    
    var body: some View {
        List {
            ForEach(persistenceManager.trackedObjects) { object in
                TrackedObjectCard(object: object)
            }
            .onDelete { indexSet in
                for index in indexSet {
                    let object = persistenceManager.trackedObjects[index]
                    persistenceManager.removeObject(id: object.id)
                }
            }
        }
        .navigationTitle("Tracked Objects")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: { persistenceManager.clearAllObjects() }) {
                    Label("Clear All", systemImage: "trash")
                }
                .disabled(persistenceManager.trackedObjects.isEmpty)
            }
        }
    }
}

struct TrackedObjectCard: View {
    let object: TrackedObject
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: object.category.icon)
                    .font(.title2)
                    .foregroundStyle(.blue)
                    .frame(width: 40)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(object.name)
                        .font(.headline)
                    
                    Text(object.category.rawValue)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Last Seen")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(object.lastSeen.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2)
                }
            }
            
            Divider()
            
            HStack(spacing: 16) {
                InfoLabel(icon: "location.fill", text: positionString)
                InfoLabel(icon: "cube", text: sizeString)
            }
        }
        .padding()
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
    
    private var positionString: String {
        String(format: "(%.2f, %.2f, %.2f)", object.position.x, object.position.y, object.position.z)
    }
    
    private var sizeString: String {
        let extent = object.boundingBox.extent
        return String(format: "%.0f×%.0f×%.0f cm", extent.x * 100, extent.y * 100, extent.z * 100)
    }
}

struct InfoLabel: View {
    let icon: String
    let text: String
    
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    NavigationStack {
        TrackedObjectsListView(persistenceManager: PersistenceManager())
    }
}
