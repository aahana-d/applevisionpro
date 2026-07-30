// ObjectFilteringSystem_iOS.swift
// iOS version of the Object Filtering System
// Manages and filters detected objects with 2D interface for iPhone/iPad
// Started 02/08/2026

import SwiftUI

// MARK: - Main App
@main
struct ObjectFilteringSystemApp: App {
    
    // iOS uses WindowGroup only (no ImmersiveSpace)
    var body: some Scene {
        WindowGroup {
            ObjectManagerView()
        }
    }
}

// MARK: - Detected Object Model
// Data model that represents one detected object in the room
struct DetectedObject: Identifiable {
    let id = UUID() // unique identifier for SwiftUI tracking
    let className: String // class label (chair, laptop, etc)
    let confidence: Float // detection confidence (0-1)
    let category: String // higher level grouping (furniture, electronics, etc)
    let position: SIMD3<Float> // 3D position (keeping for future AR integration)
    var isVisible: Bool = true
    let timestamp: Date // time object was detected
}

// MARK: - Filter Settings
// Filtering logic in one structure
struct FilterSettings {
    var showFurniture: Bool = true
    var showElectronics: Bool = true
    var showStructure: Bool = true
    var showOther: Bool = true
    var minConfidence: Float = 0.7
}

// MARK: - Shared State (Observable Object)
@Observable // Swift 5.9+ observable macro
class RoomState {
    // Source-of-truth arrays for the app
    var detectedObjects: [DetectedObject] = []
    var filterSettings = FilterSettings()
    var selectedObjectID: UUID? // tracks which object the user tapped
    
    init() {
        // seed app with sample data for testing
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
    // Returns only objects that pass both confidence and category filters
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
    
    // delete an object by ID
    func deleteObject(id: UUID) {
        detectedObjects.removeAll { $0.id == id }
    }
    
    // clear all objects in room
    func clearAll() {
        detectedObjects.removeAll()
    }
    
    // add a random object (simulates live detection input)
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

// MARK: - Object Manager View (Main Interface)
// Main screen with tabs for filtering and inspection
struct ObjectManagerView: View {
    @State private var roomState = RoomState()
    
    // UI layout
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Stats header
                statsHeader
                
                Divider()
                
                // Main content - tabs
                TabView {
                    // Tab 1: Filter Controls
                    filterControlsView
                        .tabItem {
                            Label("Filters", systemImage: "line.3.horizontal.decrease.circle")
                        }
                    
                    // Tab 2: Object List
                    objectListView
                        .tabItem {
                            Label("Objects", systemImage: "list.bullet")
                        }
                    
                    // Tab 3: Statistics
                    statisticsView
                        .tabItem {
                            Label("Stats", systemImage: "chart.bar")
                        }
                    
                    // Tab 4: Visualization (iOS-specific - replaces 3D immersive view)
                    visualizationView
                        .tabItem {
                            Label("Map", systemImage: "map")
                        }
                    // Tab 5: AR Camera
                    ContentView()
                        .tabItem {
                            Label("AR Camera", systemImage: "camera.fill")
                        }
                        .environment(roomState)
                }
            }
            .navigationTitle("Room Manager")
        }
        .environment(roomState)
    }
    
    // MARK: - Stats Header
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
    var statisticsView: some View {
        Form {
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
    
    // MARK: - Visualization Tab (NEW - iOS replacement for 3D view)
    // Shows 2D top-down map of detected objects
    var visualizationView: some View {
        GeometryReader { geometry in
            ZStack {
                // Background
                Color.gray.opacity(0.1)
                    .ignoresSafeArea()
                
                // Grid lines for reference
                Path { path in
                    let width = geometry.size.width
                    let height = geometry.size.height
                    let spacing: CGFloat = 50
                    
                    // Vertical lines
                    for x in stride(from: 0, through: width, by: spacing) {
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: height))
                    }
                    
                    // Horizontal lines
                    for y in stride(from: 0, through: height, by: spacing) {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: width, y: y))
                    }
                }
                .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                
                // Title
                VStack {
                    Text("Top-Down Room Map")
                        .font(.headline)
                        .padding(8)
                        .background(.ultraThinMaterial)
                        .cornerRadius(8)
                    
                    Spacer()
                }
                .padding(.top, 20)
                
                // Plot objects
                ForEach(roomState.filteredObjects()) { object in
                    ObjectMarker(
                        object: object,
                        isSelected: roomState.selectedObjectID == object.id,
                        geometry: geometry
                    )
                    .onTapGesture {
                        roomState.selectedObjectID = object.id
                    }
                }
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
            // Category icon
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
            
            // Confidence badge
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

// MARK: - Object Marker Component (NEW - for 2D visualization)
// Displays object as a marker on the top-down map
struct ObjectMarker: View {
    let object: DetectedObject
    let isSelected: Bool
    let geometry: GeometryProxy
    
    var body: some View {
        VStack(spacing: 4) {
            // Marker circle
            Circle()
                .fill(colorForCategory(object.category))
                .frame(width: isSelected ? 30 : 20, height: isSelected ? 30 : 20)
                .overlay(
                    Circle()
                        .stroke(Color.white, lineWidth: isSelected ? 3 : 2)
                )
            
            // Label
            if isSelected {
                VStack(spacing: 2) {
                    Text(object.className.capitalized)
                        .font(.caption)
                        .fontWeight(.bold)
                    Text("\(Int(object.confidence * 100))%")
                        .font(.caption2)
                }
                .padding(4)
                .background(.ultraThinMaterial)
                .cornerRadius(4)
            }
        }
        .position(convertToScreenPosition(object.position, in: geometry))
        .animation(.spring(response: 0.3), value: isSelected)
    }
    
    // Convert 3D position to 2D screen coordinates
    // Maps X and Z coordinates to screen space (top-down view)
    func convertToScreenPosition(_ position: SIMD3<Float>, in geometry: GeometryProxy) -> CGPoint {
        // Center of screen
        let centerX = geometry.size.width / 2
        let centerY = geometry.size.height / 2
        
        // Scale factor (adjust to fit objects nicely on screen)
        let scale: CGFloat = 80
        
        // Map 3D position to 2D screen
        // X maps to horizontal, Z maps to vertical (top-down view)
        let x = centerX + CGFloat(position.x) * scale
        let y = centerY + CGFloat(position.z) * scale
        
        return CGPoint(x: x, y: y)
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
