// ObjectFilteringSystem.swift
// Manages and filters what you can see in the room and also provides data information on the items
// Started 02/08/2026

import SwiftUI
import RealityKit

// MARK: - Main App
@main
struct ObjectFilteringSystemApp: App {

    // Body defines all scenes the app has
    var body: some SwiftUI.Scene {
        // standard 2D window
        WindowGroup {
            ObjectManagerView()
        }
        // 3D scene VisionPro/RealityKit
        ImmersiveSpace(id: "FilterSpace") {
            FilteredRoomView()
        }
    }
}

// MARK: - Detected Object Model
// Data model that represents on detected object in the room
struct DetectedObject: Identifiable {
    // identifiable feature allows for better item tracking
    let id = UUID() // unique identifier
    let className: String // class label (chair, laptop, etc)
    let confidence: Float // detection confidence (0-1)
    let category: String // higher level of item grouping (furniture, electronics, etc)
    let position: SIMD3<Float> // RealityKit --> 3D position
    var isVisible: Bool = true 
    let timestamp: Date // time object was detected
}

// MARK: - Filter Settings
// Filtering logic in one structure - "setting object" pattern
struct FilterSettings {
    var showFurniture: Bool = true
    var showElectronics: Bool = true
    var showStructure: Bool = true
    var showOther: Bool = true
    var minConfidence: Float = 0.7
}

// MARK: - Shared State (Observable Object)
// https://forums.swift.org/t/se-0395-observability/64342  
@Observable // automatically publishes changes to SwiftUI views --> replaces older ObservableObject + @Published boilerplate
class RoomState {
    // Source-of-truth arrays for the app
    var detectedObjects: [DetectedObject] = []
    var filterSettings = FilterSettings()
    var selectedObjectID: UUID? // tracks which object the user tapped
    
    init() {
        // seed app --> sample data for testing
        loadSampleDetections()
    }
    
    // mock detections (simulation of ML output)
    func loadSampleDetections() {
        detectedObjects = [
            DetectedObject(className: "chair", confidence: 0.95, category: "furniture", position: [-1, 0, -2], timestamp: Date()),
            DetectedObject(className: "chair", confidence: 0.93, category: "furniture", position: [1, 0, -2], timestamp: Date()),
            DetectedObject(className: "table", confidence: 0.92, category: "furniture", position: [0, 0, -1.5], timestamp: Date()),
            DetectedObject(className: "laptop", confidence: 0.88, category: "electronics", position: [0.3, 0.5, -1.5], timestamp: Date()),
            DetectedObject(className: "monitor", confidence: 0.85, category: "electronics", position: [-0.3, 0.5, -1.5], timestamp: Date()),
            DetectedObject(className: "bottle", confidence: 0.82, category: "other", position: [0.5, 0.3, -1.8], timestamp: Date()),
            DetectedObject(className: "keyboard", confidence: 0.78, category: "electronics", position: [0, 0.4, -1.6], timestamp: Date()),
            DetectedObject(className: "floor", confidence: 0.98, category: "structure", position: [0, -1, -2], timestamp: Date()),
            DetectedObject(className: "wall", confidence: 0.96, category: "structure", position: [0, 0, -3], timestamp: Date()),
            DetectedObject(className: "cup", confidence: 0.71, category: "other", position: [-0.5, 0.3, -1.7], timestamp: Date()),
        ]
    }
    
    // MARK: Filtering Logic
    // array.filter { } --> 2D and 3D views stay consistent
    // https://docs.swift.org/swift-book/ReferenceManual/Expressions.html#ID484 
    func filteredObjects() -> [DetectedObject] {
        detectedObjects.filter { object in
            // check confidence threshold
            guard object.confidence >= filterSettings.minConfidence else { return false }
            
            // check category visibility
            switch object.category {
            case "furniture": return filterSettings.showFurniture
            case "electronics": return filterSettings.showElectronics
            case "structure": return filterSettings.showStructure
            default: return filterSettings.showOther
            }
        }
    }
    
    // delete an object
    func deleteObject(id: UUID) {
        detectedObjects.removeAll { $0.id == id }
    }
    
    // clear all objects in room
    func clearAll() {
        detectedObjects.removeAll()
    }
    
    // add a random object --> simulation of live detection input (AI assistance used to create feature)
    func addRandomObject() {
        let classes = ["chair", "table", "laptop", "monitor", "keyboard", "mouse", "bottle", "cup", "phone"]
        let categories = ["furniture", "electronics", "other"]
        
        let randomClass = classes.randomElement()!
        let randomCategory = categories.randomElement()!
        let randomX = Float.random(in: -1.5...1.5)
        let randomY = Float.random(in: -0.5...0.5)
        let randomZ = Float.random(in: -2.5...(-1))
        
        let newObject = DetectedObject(
            className: randomClass,
            confidence: Float.random(in: 0.7...0.99),
            category: randomCategory,
            position: [randomX, randomY, randomZ],
            timestamp: Date()
        )
        
        detectedObjects.append(newObject)
    }
}

// MARK: - Object Manager View (2D Control Panel)
// main section for filtering and inspection
// https://developer.apple.com/tutorials/app-dev-training/managing-data-flow-between-views 
struct ObjectManagerView: View {
    @State private var roomState = RoomState()
    @State private var showImmersiveSpace = false // tracks immersive scene state
    // visionOS environment actions
    @Environment(\.openImmersiveSpace) var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) var dismissImmersiveSpace
    
    // UI specifics
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // stats header
                statsHeader
                
                Divider()
                
                // main content - tabs
                // https://developer.apple.com/documentation/swiftui
                TabView {
                    // tab 1: Filter Controls
                    filterControlsView
                        .tabItem {
                            Label("Filters", systemImage: "line.3.horizontal.decrease.circle")
                        }
                    
                    // tab 2: Object List
                    objectListView
                        .tabItem {
                            Label("Objects", systemImage: "list.bullet")
                        }
                    
                    // tab 3: Statistics
                    statisticsView
                        .tabItem {
                            Label("Stats", systemImage: "chart.bar")
                        }
                }
            }
            .navigationTitle("Room Manager")
            .toolbar {

                // to toggle immersive scene
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: {
                        Task {
                            if showImmersiveSpace {
                                await dismissImmersiveSpace()
                                showImmersiveSpace = false
                            } else {
                                await openImmersiveSpace(id: "FilterSpace")
                                showImmersiveSpace = true
                            }
                        }
                    }) {
                        Label(
                            showImmersiveSpace ? "Exit 3D" : "View 3D",
                            systemImage: showImmersiveSpace ? "xmark.circle" : "visionpro"
                        )
                    }
                }
            }
        }
        .environment(roomState)
    }
    
    // MARK: - Stats Header
    // for readability
    var statsHeader: some View {
        HStack(spacing: 30) {
            StatBadge(
                value: "\(roomState.detectedObjects.count)",
                label: "Total",
                color: .blue
            )
            
            StatBadge(
                value: "\(roomState.filteredObjects().count)",
                label: "Visible",
                color: .green
            )
            
            StatBadge(
                value: "\(Int(averageConfidence() * 100))%",
                label: "Avg Conf",
                color: .orange
            )
        }
        .padding()
        .background(Color.gray.opacity(0.1))
    }
    
    // MARK: - Filter Controls Tab
    // Automatically updates RoomState
    var filterControlsView: some View {
        Form {
            Section("Categories") {
                Toggle("Furniture", isOn: $roomState.filterSettings.showFurniture)
                Toggle("Electronics", isOn: $roomState.filterSettings.showElectronics)
                Toggle("Structure", isOn: $roomState.filterSettings.showStructure)
                Toggle("Other Objects", isOn: $roomState.filterSettings.showOther)
            }
            
            Section("Confidence Threshold") {
                VStack(alignment: .leading) {
                    Text("Minimum: \(Int(roomState.filterSettings.minConfidence * 100))%")
                        .font(.headline)
                    
                    Slider(value: $roomState.filterSettings.minConfidence, in: 0.5...1.0, step: 0.05)
                    
                    HStack {
                        Text("50%")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("100%")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            Section {
                Button("Reset to Defaults") {
                    roomState.filterSettings = FilterSettings()
                }
                
                Button("Show All") {
                    roomState.filterSettings.showFurniture = true
                    roomState.filterSettings.showElectronics = true
                    roomState.filterSettings.showStructure = true
                    roomState.filterSettings.showOther = true
                    roomState.filterSettings.minConfidence = 0.5
                }
                
                Button("Hide All", role: .destructive) {
                    roomState.filterSettings.showFurniture = false
                    roomState.filterSettings.showElectronics = false
                    roomState.filterSettings.showStructure = false
                    roomState.filterSettings.showOther = false
                }
            }
        }
    }
    
    // MARK: - Object List Tab
    var objectListView: some View {
        List {
            ForEach(roomState.filteredObjects()) { object in
                ObjectRow(object: object)
                    .onTapGesture {
                        roomState.selectedObjectID = object.id
                    }
            }
            .onDelete { indexSet in
                let filtered = roomState.filteredObjects()
                for index in indexSet {
                    roomState.deleteObject(id: filtered[index].id)
                }
            }
        }
        .overlay {
            if roomState.filteredObjects().isEmpty {
                ContentUnavailableView(
                    "No Objects Visible",
                    systemImage: "eye.slash",
                    description: Text("Adjust filters to see objects")
                )
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button(action: { roomState.addRandomObject() }) {
                    Label("Add Object", systemImage: "plus")
                }
                
                Spacer()
                
                Button(role: .destructive, action: { roomState.clearAll() }) {
                    Label("Clear All", systemImage: "trash")
                }
            }
        }
    }
    
    // MARK: - Statistics Tab
    // distribution of different confidence levels of the object detection
    var statisticsView: some View {
        List {
            Section("By Category") {
                ForEach(categoryBreakdown(), id: \.0) { category, count in
                    HStack {
                        Text(category.capitalized)
                        Spacer()
                        Text("\(count)")
                            .fontWeight(.bold)
                            .foregroundColor(.blue)
                    }
                }
            }
            
            Section("Confidence Distribution") {
                HStack {
                    Text("High (>90%)")
                    Spacer()
                    Text("\(confidenceBreakdown().high)")
                        .foregroundColor(.green)
                }
                
                HStack {
                    Text("Medium (70-90%)")
                    Spacer()
                    Text("\(confidenceBreakdown().medium)")
                        .foregroundColor(.orange)
                }
                
                HStack {
                    Text("Low (<70%)")
                    Spacer()
                    Text("\(confidenceBreakdown().low)")
                        .foregroundColor(.red)
                }
            }
            
            Section("Detection Info") {
                LabeledContent("Oldest Detection", value: oldestDetection())
                LabeledContent("Newest Detection", value: newestDetection())
            }
        }
    }
    
    // MARK: - Helper Functions
    
    func averageConfidence() -> Float {
        guard !roomState.detectedObjects.isEmpty else { return 0 }
        let sum = roomState.detectedObjects.reduce(0.0) { $0 + $1.confidence }
        return sum / Float(roomState.detectedObjects.count)
    }
    
    func categoryBreakdown() -> [(String, Int)] {
        var counts: [String: Int] = [:]
        for object in roomState.detectedObjects {
            counts[object.category, default: 0] += 1
        }
        return counts.sorted { $0.key < $1.key }
    }
    
    func confidenceBreakdown() -> (high: Int, medium: Int, low: Int) {
        var high = 0, medium = 0, low = 0
        for object in roomState.detectedObjects {
            if object.confidence > 0.9 { high += 1 }
            else if object.confidence > 0.7 { medium += 1 }
            else { low += 1 }
        }
        return (high, medium, low)
    }
    
    func oldestDetection() -> String {
        guard let oldest = roomState.detectedObjects.min(by: { $0.timestamp < $1.timestamp }) else {
            return "N/A"
        }
        return oldest.className
    }
    
    func newestDetection() -> String {
        guard let newest = roomState.detectedObjects.max(by: { $0.timestamp < $1.timestamp }) else {
            return "N/A"
        }
        return newest.className
    }
}

// MARK: - Object Row Component
struct ObjectRow: View {
    let object: DetectedObject
    
    var body: some View {
        HStack(spacing: 12) {
            // category icon
            Image(systemName: iconForCategory(object.category))
                .font(.title2)
                .foregroundColor(colorForCategory(object.category))
                .frame(width: 40)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(object.className.capitalized)
                    .font(.headline)
                
                Text(object.category.capitalized)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            // confidence badge
            Text("\(Int(object.confidence * 100))%")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(colorForConfidence(object.confidence))
                .cornerRadius(8)
        }
    }
    
    func iconForCategory(_ category: String) -> String {
        switch category {
        case "furniture": return "chair.fill"
        case "electronics": return "laptopcomputer"
        case "structure": return "square.grid.3x3"
        default: return "cube.fill"
        }
    }
    
    func colorForCategory(_ category: String) -> Color {
        switch category {
        case "furniture": return .brown
        case "electronics": return .blue
        case "structure": return .gray
        default: return .orange
        }
    }
    
    func colorForConfidence(_ confidence: Float) -> Color {
        if confidence > 0.9 { return .green }
        else if confidence > 0.7 { return .orange }
        else { return .red }
    }
}

// MARK: - Stat Badge Component
struct StatBadge: View {
    let value: String
    let label: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(color)
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - Immersive 3D View
struct FilteredRoomView: View {
    @Environment(RoomState.self) private var roomState
    
    var body: some View {
        RealityView { content in
            // initial setup
            updateObjects(in: content)
            
            // adds floor reference
            let floor = createFloor()
            content.add(floor)
            
        } update: { content in
            // updates when filter changes
            updateObjects(in: content)
        }
    }
    
    func updateObjects(in content: RealityViewContent) {
        // removes all existing objects
        content.entities.forEach { $0.removeFromParent() }
        
        // adds only filtered objects
        for object in roomState.filteredObjects() {
            let entity = createObjectEntity(for: object)
            content.add(entity)
        }
        
        // re-add floor
        let floor = createFloor()
        content.add(floor)
    }
    // https://developer.apple.com/documentation/realitykit 
    // https://developer.apple.com/documentation/realitykit/realityview 
    func createObjectEntity(for object: DetectedObject) -> Entity {
        let mesh = MeshResource.generateBox(size: 0.2)
        var material = UnlitMaterial()
        material.color = .init(tint: UIColor(colorForCategory(object.category)).withAlphaComponent(0.7))
        
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = object.position
        
        return entity
    }
    
    func createFloor() -> ModelEntity {
        let mesh = MeshResource.generatePlane(width: 5, depth: 5)
        var material = SimpleMaterial()
        material.color = .init(tint: .gray.withAlphaComponent(0.2))
        
        let floor = ModelEntity(mesh: mesh, materials: [material])
        floor.position = [0, -1, -2]
        
        return floor
    }
    
    func colorForCategory(_ category: String) -> Color {
        switch category {
        case "furniture": return .brown
        case "electronics": return .blue
        case "structure": return .gray
        default: return .orange
        }
    }
}

// MARK: - Preview
#Preview {
    ObjectManagerView()
}
