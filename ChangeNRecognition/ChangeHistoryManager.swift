import Foundation
import SwiftUI

// Writes every MeshChangeReport produced by ChangeDetectionEngine to a
// timestamped JSON log on disk so the full scan history survives app restarts.
//
// Each entry is stored as a ChangeHistoryEntry — a Codable snapshot of the
// report's key metrics plus region and object counts. The raw vertex arrays
// are not stored (they would be hundreds of MB) but every number shown in
// ChangeDetectionResultsView is captured.
//
// The manager also exposes derived statistics (most-changed region, trend over
// last N scans) that the ChangeHistoryView uses to surface patterns.

@MainActor
@Observable
class ChangeHistoryManager {

    private(set) var entries: [ChangeHistoryEntry] = []

    private let historyFilePath: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory,
                                             in: .userDomainMask)[0]
        historyFilePath = docs.appendingPathComponent("change_history.json")
        loadHistory()
    }


    /// Call this immediately after ChangeDetectionEngine.detectMeshChanges() returns.
    /// Pass the full engine state so displaced objects and pose changes are captured too.
    func record(report: MeshChangeReport,
                displacedObjects: [DisplacedObject],
                poseChanges: [PoseDisplacement],
                roomName: String) {

        let entry = ChangeHistoryEntry(
            id: UUID(),
            timestamp: report.timestamp,
            roomName: roomName,
            masterScanDate: report.masterScanDate,
            changePercentage: report.changePercentage,
            averageDisplacement: report.averageDisplacement,
            maxDisplacement: report.maxDisplacement,
            displacedVertexCount: report.displacedVertexCount,
            totalVertexCount: report.currentVertexCount,
            changedRegionCount: report.changedRegions.count,
            overallSeverity: report.overallSeverity.rawValue,
            displacedObjectCount: displacedObjects.count,
            missingObjectCount: displacedObjects.filter { $0.isMissing }.count,
            poseChangeCount: poseChanges.count,
            displacedObjectNames: displacedObjects.map { $0.originalObject.name },
            topRegions: report.changedRegions.prefix(3).map { region in
                RegionSnapshot(
                    centerX: region.center.x,
                    centerY: region.center.y,
                    centerZ: region.center.z,
                    affectedVertices: region.affectedVertices,
                    averageDisplacement: region.averageDisplacement
                )
            }
        )

        entries.insert(entry, at: 0)   // newest first
        saveHistory()

        print("ChangeHistoryManager: Recorded entry \(entry.id) — \(String(format: "%.1f", entry.changePercentage))% change")
    }


    /// Average change percentage across the last `n` scans.
    func averageChangePercentage(last n: Int = 10) -> Float {
        let slice = entries.prefix(n)
        guard !slice.isEmpty else { return 0 }
        return slice.map { $0.changePercentage }.reduce(0, +) / Float(slice.count)
    }

    /// Returns true if the change percentage trend is increasing over the last `n` scans.
    func isTrendingWorse(last n: Int = 5) -> Bool {
        let slice = entries.prefix(n).map { $0.changePercentage }
        guard slice.count >= 2 else { return false }
        // Simple linear trend: compare first half average to second half average
        let mid = slice.count / 2
        let firstHalf = slice.suffix(from: mid).reduce(0, +) / Float(slice.count - mid)
        let secondHalf = slice.prefix(mid).reduce(0, +) / Float(mid)
        return secondHalf > firstHalf
    }

    /// Object name that has appeared as displaced most frequently across all history.
    func mostFrequentlyDisplacedObject() -> String? {
        var counts: [String: Int] = [:]
        for entry in entries {
            for name in entry.displacedObjectNames {
                counts[name, default: 0] += 1
            }
        }
        return counts.max(by: { $0.value < $1.value })?.key
    }

    /// Entries filtered to a specific severity level.
    func entries(withSeverity severity: String) -> [ChangeHistoryEntry] {
        entries.filter { $0.overallSeverity == severity }
    }


    func deleteEntry(id: UUID) {
        entries.removeAll { $0.id == id }
        saveHistory()
    }

    func clearHistory() {
        entries.removeAll()
        saveHistory()
    }

    private func saveHistory() {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = .prettyPrinted
            let data = try encoder.encode(entries)
            try data.write(to: historyFilePath)
        } catch {
            print("ChangeHistoryManager: Save failed — \(error)")
        }
    }

    private func loadHistory() {
        guard FileManager.default.fileExists(atPath: historyFilePath.path) else { return }
        do {
            let data = try Data(contentsOf: historyFilePath)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            entries = try decoder.decode([ChangeHistoryEntry].self, from: data)
            print("ChangeHistoryManager: Loaded \(entries.count) history entries")
        } catch {
            print("ChangeHistoryManager: Load failed — \(error)")
        }
    }
}


struct ChangeHistoryEntry: Codable, Identifiable {
    let id: UUID
    let timestamp: Date
    let roomName: String
    let masterScanDate: Date

    // Mesh metrics
    let changePercentage: Float
    let averageDisplacement: Float
    let maxDisplacement: Float
    let displacedVertexCount: Int
    let totalVertexCount: Int
    let changedRegionCount: Int
    let overallSeverity: String

    // Object metrics
    let displacedObjectCount: Int
    let missingObjectCount: Int
    let poseChangeCount: Int
    let displacedObjectNames: [String]

    // Top changed regions (lightweight snapshot, not full vertex data)
    let topRegions: [RegionSnapshot]
}

struct RegionSnapshot: Codable {
    let centerX: Float
    let centerY: Float
    let centerZ: Float
    let affectedVertices: Int
    let averageDisplacement: Float
}


struct ChangeHistoryView: View {
    @Bindable var historyManager: ChangeHistoryManager
    @State private var selectedSeverityFilter: String = "All"

    private let severityOptions = ["All", "Minor", "Moderate", "Major", "Critical"]

    var filteredEntries: [ChangeHistoryEntry] {
        if selectedSeverityFilter == "All" { return historyManager.entries }
        return historyManager.entries(withSeverity: selectedSeverityFilter)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {

                // Summary banner
                if !historyManager.entries.isEmpty {
                    SummaryBanner(historyManager: historyManager)
                        .padding()
                }

                // Severity filter
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(severityOptions, id: \.self) { option in
                            Button(option) {
                                selectedSeverityFilter = option
                            }
                            .buttonStyle(.bordered)
                            .tint(selectedSeverityFilter == option ? .blue : .secondary)
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.bottom, 8)

                if filteredEntries.isEmpty {
                    ContentUnavailableView(
                        "No History Yet",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("Run a change detection scan to start recording history.")
                    )
                } else {
                    List {
                        ForEach(filteredEntries) { entry in
                            NavigationLink(destination: ChangeHistoryDetailView(entry: entry)) {
                                ChangeHistoryRow(entry: entry)
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                historyManager.deleteEntry(id: filteredEntries[index].id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Scan History")
            .toolbar {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Clear All") {
                        historyManager.clearHistory()
                    }
                    .disabled(historyManager.entries.isEmpty)
                }
            }
        }
        .frame(width: 700, height: 900)
    }
}


struct SummaryBanner: View {
    let historyManager: ChangeHistoryManager

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 20) {
                SummaryMetric(
                    value: "\(historyManager.entries.count)",
                    label: "Total Scans",
                    icon: "list.number",
                    color: .blue
                )
                SummaryMetric(
                    value: String(format: "%.1f%%", historyManager.averageChangePercentage()),
                    label: "Avg Change",
                    icon: "chart.line.uptrend.xyaxis",
                    color: historyManager.isTrendingWorse() ? .red : .green
                )
                SummaryMetric(
                    value: "\(historyManager.entries(withSeverity: "Critical").count)",
                    label: "Critical Scans",
                    icon: "xmark.octagon.fill",
                    color: .red
                )
            }

            if let frequent = historyManager.mostFrequentlyDisplacedObject() {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Most moved: \(frequent)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if historyManager.isTrendingWorse() {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.right.circle.fill")
                        .foregroundStyle(.red)
                    Text("Change rate is increasing over recent scans")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding()
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct SummaryMetric: View {
    let value: String
    let label: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(value)
                .font(.title2)
                .fontWeight(.bold)
                .foregroundStyle(color)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}


struct ChangeHistoryRow: View {
    let entry: ChangeHistoryEntry

    var body: some View {
        HStack(spacing: 14) {
            // Severity colour dot
            Circle()
                .fill(severityColor)
                .frame(width: 12, height: 12)

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline)

                HStack(spacing: 12) {
                    Label(String(format: "%.1f%%", entry.changePercentage), systemImage: "waveform.path.ecg")
                    if entry.displacedObjectCount > 0 {
                        Label("\(entry.displacedObjectCount) displaced", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    if entry.missingObjectCount > 0 {
                        Label("\(entry.missingObjectCount) missing", systemImage: "xmark.circle")
                            .foregroundStyle(.red)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Text(entry.overallSeverity)
                .font(.caption)
                .fontWeight(.semibold)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(severityColor.opacity(0.15))
                .clipShape(Capsule())
        }
        .padding(.vertical, 4)
    }

    private var severityColor: Color {
        switch entry.overallSeverity {
        case "Minor":    return .green
        case "Moderate": return .yellow
        case "Major":    return .orange
        case "Critical": return .red
        default:         return .gray
        }
    }
}


struct ChangeHistoryDetailView: View {
    let entry: ChangeHistoryEntry

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {

                // Header
                VStack(spacing: 8) {
                    Text(entry.timestamp.formatted(date: .complete, time: .shortened))
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(entry.roomName)
                        .font(.largeTitle)
                        .fontWeight(.bold)
                    Text("Severity: \(entry.overallSeverity)")
                        .font(.headline)
                        .foregroundStyle(severityColor)
                }
                .padding()

                // Mesh metrics
                GroupBox("Mesh Analysis") {
                    VStack(spacing: 8) {
                        DetailRow(label: "Change Percentage",
                                  value: String(format: "%.2f%%", entry.changePercentage))
                        DetailRow(label: "Vertices Changed",
                                  value: "\(entry.displacedVertexCount) / \(entry.totalVertexCount)")
                        DetailRow(label: "Average Displacement",
                                  value: String(format: "%.2f cm", entry.averageDisplacement * 100))
                        DetailRow(label: "Max Displacement",
                                  value: String(format: "%.2f cm", entry.maxDisplacement * 100))
                        DetailRow(label: "Changed Regions",
                                  value: "\(entry.changedRegionCount)")
                    }
                    .padding(.top, 4)
                }

                // Object metrics
                GroupBox("Object Analysis") {
                    VStack(spacing: 8) {
                        DetailRow(label: "Displaced Objects",
                                  value: "\(entry.displacedObjectCount)")
                        DetailRow(label: "Missing Objects",
                                  value: "\(entry.missingObjectCount)")
                        DetailRow(label: "Pose Changes",
                                  value: "\(entry.poseChangeCount)")
                        if !entry.displacedObjectNames.isEmpty {
                            DetailRow(label: "Affected Objects",
                                      value: entry.displacedObjectNames.joined(separator: ", "))
                        }
                    }
                    .padding(.top, 4)
                }

                // Top regions
                if !entry.topRegions.isEmpty {
                    GroupBox("Top Changed Regions") {
                        VStack(spacing: 8) {
                            ForEach(Array(entry.topRegions.enumerated()), id: \.offset) { i, region in
                                DetailRow(
                                    label: "Region \(i + 1)",
                                    value: String(format: "(%.1f, %.1f, %.1f) — %d verts, %.1f cm avg",
                                                  region.centerX, region.centerY, region.centerZ,
                                                  region.affectedVertices,
                                                  region.averageDisplacement * 100)
                                )
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                Spacer()
            }
            .padding()
        }
        .navigationTitle("Scan Detail")
    }

    private var severityColor: Color {
        switch entry.overallSeverity {
        case "Minor":    return .green
        case "Moderate": return .yellow
        case "Major":    return .orange
        case "Critical": return .red
        default:         return .gray
        }
    }
}

struct DetailRow: View {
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
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 2)
    }
}
