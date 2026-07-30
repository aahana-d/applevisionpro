import SwiftUI

struct ChangeDetectionResultsView: View {
    @Bindable var changeDetection: ChangeDetectionEngine
    let onDismiss: () -> Void
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Header
                    VStack(spacing: 12) {
                        Image(systemName: severityIcon)
                            .font(.system(size: 60))
                            .foregroundStyle(severityColor)
                        
                        Text("Change Detection Report")
                            .font(.largeTitle)
                            .fontWeight(.bold)
                        
                        if let report = changeDetection.meshChanges {
                            Text("Compared to \(report.masterScanDate.formatted(date: .abbreviated, time: .shortened))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding()
                    
                    // Overall Status
                    if let report = changeDetection.meshChanges {
                        OverallStatusCard(report: report)
                    }
                    
                    // Displaced Objects
                    if !changeDetection.displacedObjects.isEmpty {
                        DisplacedObjectsSection(objects: changeDetection.displacedObjects)
                    }
                    
                    // FIX: PoseChangesSection moved here into ChangeDetectionResultsView
                    // where changeDetection is in scope, removed from DisplacedObjectsSection
                    if !changeDetection.poseChanges.isEmpty {
                        PoseChangesSection(changes: changeDetection.poseChanges)
                    }
                    
                    // Mesh Changes
                    if let report = changeDetection.meshChanges {
                        MeshChangesSection(report: report)
                    }
                    
                    // Changed Regions
                    if let report = changeDetection.meshChanges, !report.changedRegions.isEmpty {
                        ChangedRegionsSection(regions: report.changedRegions)
                    }
                    
                    // Recommendations
                    RecommendationsSection(changeDetection: changeDetection)
                }
                .padding()
            }
            .frame(width: 700, height: 900)
            .navigationTitle("Change Detection")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        onDismiss()
                    }
                }
            }
        }
    }
    
    private var severityIcon: String {
        guard let report = changeDetection.meshChanges else {
            return "questionmark.circle"
        }
        return report.overallSeverity.icon
    }
    
    private var severityColor: Color {
        guard let report = changeDetection.meshChanges else {
            return .gray
        }
        
        switch report.overallSeverity {
        case .minor: return .green
        case .moderate: return .yellow
        case .major: return .orange
        case .critical: return .red
        }
    }
}

// MARK: - Overall Status Card

struct OverallStatusCard: View {
    let report: MeshChangeReport
    
    var body: some View {
        VStack(spacing: 16) {
            Text("Overall Status: \(report.overallSeverity.rawValue)")
                .font(.title2)
                .fontWeight(.bold)
            
            HStack(spacing: 20) {
                MetricCard(
                    value: String(format: "%.1f%%", report.changePercentage),
                    label: "Changed",
                    color: metricColor(for: report.changePercentage)
                )
                
                MetricCard(
                    value: String(format: "%.1f cm", report.averageDisplacement * 100),
                    label: "Avg Displacement",
                    color: .blue
                )
                
                MetricCard(
                    value: String(format: "%.1f cm", report.maxDisplacement * 100),
                    label: "Max Displacement",
                    color: .orange
                )
            }
        }
        .padding()
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
    
    private func metricColor(for percentage: Float) -> Color {
        if percentage < 5 { return .green }
        if percentage < 15 { return .yellow }
        if percentage < 30 { return .orange }
        return .red
    }
}

struct MetricCard: View {
    let value: String
    let label: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 8) {
            Text(value)
                .font(.title)
                .fontWeight(.bold)
                .foregroundStyle(color)
            
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Displaced Objects Section

struct DisplacedObjectsSection: View {
    let objects: [DisplacedObject]
    
    // FIX: Removed the stray `if !changeDetection.poseChanges.isEmpty` block that was
    // incorrectly placed inside this struct's body after the closing brace of the VStack.
    // changeDetection is not in scope here. The PoseChangesSection call now lives in
    // ChangeDetectionResultsView where changeDetection is accessible.
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Displaced Objects")
                    .font(.title2)
                    .fontWeight(.bold)
                Spacer()
                Text("\(objects.count)")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            
            ForEach(objects) { displaced in
                DisplacedObjectRow(object: displaced)
            }
        }
        .padding()
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct DisplacedObjectRow: View {
    let object: DisplacedObject
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: object.isMissing ? "xmark.circle.fill" : "arrow.right.circle.fill")
                .font(.title2)
                .foregroundStyle(severityColor)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(object.originalObject.name)
                    .font(.headline)
                
                if object.isMissing {
                    Text("Object not detected - may be missing")
                        .font(.caption)
                        .foregroundStyle(.red)
                } else {
                    Text("Moved \(String(format: "%.1f cm", object.displacement * 100))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            Spacer()
            
            Text(object.severity.rawValue)
                .font(.caption)
                .fontWeight(.semibold)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(severityColor.opacity(0.2))
                .clipShape(Capsule())
        }
        .padding()
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
    
    private var severityColor: Color {
        switch object.severity {
        case .minor: return .green
        case .moderate: return .yellow
        case .major: return .orange
        case .critical: return .red
        }
    }
}

// MARK: - Mesh Changes Section

struct MeshChangesSection: View {
    let report: MeshChangeReport
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "waveform.path.ecg")
                    .foregroundStyle(.blue)
                Text("Mesh Analysis")
                    .font(.title2)
                    .fontWeight(.bold)
            }
            
            VStack(spacing: 8) {
                MeshStatRow(label: "Vertices Changed", value: "\(report.displacedVertexCount) / \(report.currentVertexCount)")
                MeshStatRow(label: "Change Percentage", value: String(format: "%.2f%%", report.changePercentage))
                MeshStatRow(label: "Average Displacement", value: String(format: "%.2f cm", report.averageDisplacement * 100))
                MeshStatRow(label: "Maximum Displacement", value: String(format: "%.2f cm", report.maxDisplacement * 100))
            }
        }
        .padding()
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct MeshStatRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline)
                .fontWeight(.semibold)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Changed Regions Section

struct ChangedRegionsSection: View {
    let regions: [ChangedRegion]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "map.fill")
                    .foregroundStyle(.purple)
                Text("Changed Regions")
                    .font(.title2)
                    .fontWeight(.bold)
                Spacer()
                Text("\(regions.count)")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            
            ForEach(Array(regions.prefix(5))) { region in
                ChangedRegionRow(region: region)
            }
            
            if regions.count > 5 {
                Text("+ \(regions.count - 5) more regions")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
        .padding()
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct ChangedRegionRow: View {
    let region: ChangedRegion
    
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Region at (\(String(format: "%.1f, %.1f, %.1f", region.center.x, region.center.y, region.center.z)))")
                    .font(.subheadline)
                
                Text("\(region.affectedVertices) vertices, avg: \(String(format: "%.1f cm", region.averageDisplacement * 100))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            Spacer()
        }
        .padding()
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Recommendations Section

struct RecommendationsSection: View {
    let changeDetection: ChangeDetectionEngine
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "lightbulb.fill")
                    .foregroundStyle(.yellow)
                Text("Recommendations")
                    .font(.title2)
                    .fontWeight(.bold)
            }
            
            if let report = changeDetection.meshChanges {
                ForEach(getRecommendations(for: report), id: \.self) { recommendation in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                        Text(recommendation)
                            .font(.subheadline)
                    }
                }
            }
        }
        .padding()
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
    
    private func getRecommendations(for report: MeshChangeReport) -> [String] {
        var recommendations: [String] = []
        
        if report.changePercentage > 30 {
            recommendations.append("Major changes detected - consider recapturing master mesh")
        }
        
        if !changeDetection.displacedObjects.isEmpty {
            recommendations.append("Check displaced objects and return them to original positions")
        }
        
        if report.changePercentage < 5 {
            recommendations.append("Minimal changes detected - room is in good compliance")
        } else if report.changePercentage < 15 {
            recommendations.append("Moderate changes - perform standard lab maintenance check")
        }
        
        if report.changedRegions.count > 10 {
            recommendations.append("Multiple change clusters detected - conduct thorough room inspection")
        }
        
        if recommendations.isEmpty {
            recommendations.append("No specific actions needed at this time")
        }
        
        return recommendations
    }
}

// MARK: - Pose Changes Section

struct PoseChangesSection: View {
    let changes: [PoseDisplacement]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "rotate.3d")
                    .foregroundStyle(.purple)
                Text("Pose Changes")
                    .font(.title2)
                    .fontWeight(.bold)
                Spacer()
                Text("\(changes.count)")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            
            ForEach(changes) { change in
                PoseChangeRow(change: change)
            }
        }
        .padding()
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct PoseChangeRow: View {
    let change: PoseDisplacement
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "rotate.3d.fill")
                .font(.title2)
                .foregroundStyle(severityColor)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(change.object.name)
                    .font(.headline)
                
                HStack(spacing: 16) {
                    Text("Moved: \(String(format: "%.1f cm", simd_length(change.positionDelta) * 100))")
                        .font(.caption)
                    
                    Text("Rotated: \(String(format: "%.1f°", change.rotationDelta * 180 / .pi))")
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
            }
            
            Spacer()
            
            Text(change.severity.rawValue)
                .font(.caption)
                .fontWeight(.semibold)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(severityColor.opacity(0.2))
                .clipShape(Capsule())
        }
        .padding()
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
    
    private var severityColor: Color {
        switch change.severity {
        case .minor: return .green
        case .moderate: return .yellow
        case .major: return .orange
        case .critical: return .red
        }
    }
}

#Preview {
    ChangeDetectionResultsView(
        changeDetection: ChangeDetectionEngine(),
        onDismiss: {}
    )
}
