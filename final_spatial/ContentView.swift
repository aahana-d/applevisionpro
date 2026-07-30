// ContentView.swift
// RoomMapper  —  MODIFIED for merged app
//
// ── Changes from original ─────────────────────────────────────────────────────
// 1. Accepts AppModel and CameraManager injected from SpatialTrackingApp.
// 2. "Change Detection" button at the bottom of the main page navigates to
//    SpatialTrackingContentView (the VIP scan-and-diff page).
// 3. After the HybridSpace session ends (isSpaceShown → false), a
//    confirmationDialog offers to save the just-completed scan as a master
//    mesh in the VIP persistence layer.  If the user accepts and a master
//    already exists, the old master AND compare meshes are deleted first.
// 4. All original RoomMapper UI (surface filters, toggles, inventory button,
//    feature cards) is preserved exactly — nothing removed.
// ─────────────────────────────────────────────────────────────────────────────

import SwiftUI

// MARK: - Surface Filter Models (unchanged from original)

enum FilterGroupTab: String, CaseIterable {
    case surfaceType     = "Surface"
    case objectCategory  = "Object"
    case spatialRole     = "Spatial"

    var icon: String {
        switch self {
        case .surfaceType:    return "square.3.layers.3d"
        case .objectCategory: return "cube.fill"
        case .spatialRole:    return "arrow.up.and.down.and.arrow.left.and.right"
        }
    }
}

struct SurfaceFilter: Identifiable, Hashable {
    let id: String
    let label: String
    let icon: String
    let tab: FilterGroupTab
}

extension SurfaceFilter {
    static let allFilters: [SurfaceFilter] = [
        SurfaceFilter(id: "floor",      label: "Floor",      icon: "square.fill",                 tab: .surfaceType),
        SurfaceFilter(id: "wall",       label: "Wall",       icon: "rectangle.portrait.fill",     tab: .surfaceType),
        SurfaceFilter(id: "ceiling",    label: "Ceiling",    icon: "square.tophalf.filled",       tab: .surfaceType),
        SurfaceFilter(id: "window",     label: "Window",     icon: "window.casement",             tab: .surfaceType),
        SurfaceFilter(id: "door",       label: "Door",       icon: "door.left.hand.open",         tab: .surfaceType),
        SurfaceFilter(id: "furniture",  label: "Furniture",  icon: "sofa.fill",                   tab: .objectCategory),
        SurfaceFilter(id: "openings",   label: "Openings",   icon: "door.sliding.left.hand.open", tab: .objectCategory),
        SurfaceFilter(id: "table",      label: "Table",      icon: "table.furniture.fill",        tab: .objectCategory),
        SurfaceFilter(id: "horizontal", label: "Horizontal", icon: "arrow.left.and.right",        tab: .spatialRole),
        SurfaceFilter(id: "vertical",   label: "Vertical",   icon: "arrow.up.and.down",           tab: .spatialRole),
        SurfaceFilter(id: "diagonal",   label: "Diagonal",   icon: "arrow.up.right",              tab: .spatialRole),
    ]
    static func filters(for tab: FilterGroupTab) -> [SurfaceFilter] { allFilters.filter { $0.tab == tab } }
}

// MARK: - Reusable UI primitives (unchanged)

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .padding(padding)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1))
    }
}

struct SectionHeader: View {
    let title: String
    let icon: String
    var action: (() -> Void)? = nil
    var actionLabel: String = ""
    var actionDestructive: Bool = false
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                .tracking(0.5).textCase(.uppercase)
            Spacer()
            if let action, !actionLabel.isEmpty {
                Button(action: action) {
                    Text(actionLabel).font(.caption.weight(.medium))
                        .foregroundStyle(actionDestructive ? .red : .accentColor)
                }.buttonStyle(.plain)
            }
        }
    }
}

struct FilterChip: View {
    let filter: SurfaceFilter
    let isSelected: Bool
    let onTap: () -> Void
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 5) {
                Image(systemName: filter.icon).font(.system(size: 11, weight: .medium))
                Text(filter.label).font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
            .overlay(Capsule().stroke(isSelected ? Color.accentColor.opacity(0.7) : Color.secondary.opacity(0.3), lineWidth: 1))
            .clipShape(Capsule())
            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isSelected)
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        var height: CGFloat = 0; var x: CGFloat = 0; var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width && x > 0 { height += rowHeight + spacing; x = 0; rowHeight = 0 }
            x += size.width + spacing; rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: height + rowHeight)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX; var y = bounds.minY; var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX { y += rowHeight + spacing; x = bounds.minX; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing; rowHeight = max(rowHeight, size.height)
        }
    }
}

struct ToggleRow: View {
    let icon: String
    let label: String
    let description: String
    @Binding var value: Bool
    var iconColor: Color = .accentColor
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(iconColor.opacity(0.15)).frame(width: 34, height: 34)
                Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(iconColor)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: 15, weight: .medium))
                Text(description).font(.system(size: 12)).foregroundStyle(.tertiary)
            }
            Spacer()
            Toggle("", isOn: $value).labelsHidden()
        }
    }
}

struct SurfaceFilterPanel: View {
    @Binding var selectedTab: FilterGroupTab
    @Binding var activeFilters: Set<String>
    private var currentFilters: [SurfaceFilter] { SurfaceFilter.filters(for: selectedTab) }
    private var isFiltering: Bool { !activeFilters.isEmpty }
    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: "Surface Filters", icon: "line.3.horizontal.decrease.circle",
                    action: isFiltering ? { withAnimation { activeFilters.removeAll() } } : nil,
                    actionLabel: isFiltering ? "Clear \(activeFilters.count)" : "",
                    actionDestructive: true)
                if isFiltering {
                    HStack(spacing: 6) {
                        Image(systemName: "eye.slash").font(.system(size: 11, weight: .medium))
                        Text("Showing \(activeFilters.count) surface type\(activeFilters.count == 1 ? "" : "s")")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.orange.opacity(0.1)).clipShape(Capsule())
                    .transition(.scale.combined(with: .opacity))
                }
                Picker("Group", selection: $selectedTab) {
                    ForEach(FilterGroupTab.allCases, id: \.self) { tab in
                        Label(tab.rawValue, systemImage: tab.icon).tag(tab)
                    }
                }.pickerStyle(.segmented)
                FlowLayout(spacing: 7) {
                    ForEach(currentFilters) { filter in
                        FilterChip(filter: filter, isSelected: activeFilters.contains(filter.id)) {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                if activeFilters.contains(filter.id) { activeFilters.remove(filter.id) }
                                else { activeFilters.insert(filter.id) }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct LegendDot: View {
    let color: Color; let label: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}

struct RMFeatureRow: View {
    // Renamed from FeatureRow → RMFeatureRow to avoid conflict with VIP's FeatureRow
    let icon: String; let text: String; let color: Color
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(color).frame(width: 22)
            Text(text).font(.system(size: 14)).foregroundStyle(.primary.opacity(0.85))
            Spacer()
        }
    }
}

struct HowToStep: View {
    let number: String; let text: LocalizedStringKey
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(.cyan.opacity(0.8)).clipShape(Circle())
            Text(text).font(.system(size: 14)).foregroundStyle(.primary.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Main ContentView

struct ContentView: View {
    @Environment(\.openImmersiveSpace)    var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) var dismissImmersiveSpace
    @Environment(RoomState.self)          var roomState

    @Bindable var meshManager:  MeshManager
    var appModel:               AppModel        // injected — used for post-scan save offer
    var cameraManager:          CameraManager   // injected — status display

    @State private var isSpaceShown         = false
    @State private var selectedFilterTab:   FilterGroupTab = .surfaceType
    @State private var activeFilters:       Set<String>    = []

    // ── Post-scan save offer ──────────────────────────────────────────────────
    // Shown after the user closes the HybridSpace session, offering to save
    // the completed scan as a master mesh in the VIP persistence layer.
    @State private var showPostScanOffer    = false
    @State private var showSaveMasterSheet  = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {

                    // ── Hero Header ───────────────────────────────────────────
                    VStack(spacing: 6) {
                        HStack(spacing: 10) {
                            Image(systemName: "cube.transparent.fill")
                                .font(.system(size: 28, weight: .light)).foregroundStyle(.cyan)
                            Text("RoomMapper")
                                .font(.system(size: 32, weight: .semibold, design: .rounded))
                        }
                        Text("Spatial Scene Reconstruction")
                            .font(.system(size: 15, weight: .regular)).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8).padding(.bottom, 4)

                    // ── Primary Session Button ────────────────────────────────
                    // START / STOP the RoomMapper HybridSpace (mesh + YOLO scan).
                    Button {
                        Task {
                            if isSpaceShown {
                                await dismissImmersiveSpace()
                                isSpaceShown = false
                                // Offer to save the just-finished scan as master mesh
                                showPostScanOffer = true
                            } else {
                                let result = await openImmersiveSpace(id: "HybridSpace")
                                if case .opened = result { isSpaceShown = true }
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(isSpaceShown ? .red.opacity(0.2) : .cyan.opacity(0.2))
                                    .frame(width: 40, height: 40)
                                Image(systemName: isSpaceShown ? "stop.fill" : "play.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(isSpaceShown ? .red : .cyan)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(isSpaceShown ? "Stop Session" : "Start Mapping")
                                    .font(.system(size: 17, weight: .semibold))
                                Text(isSpaceShown ? "Tap to end room mapping" : "Begin spatial reconstruction")
                                    .font(.system(size: 12)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 18).padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(isSpaceShown ? .red.opacity(0.08) : .cyan.opacity(0.08))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(isSpaceShown ? .red.opacity(0.4) : .cyan.opacity(0.4), lineWidth: 1.5)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isSpaceShown)

                    // ── Session Active Controls ───────────────────────────────
                    if isSpaceShown {
                        HStack(spacing: 8) {
                            Circle().fill(.green).frame(width: 7, height: 7)
                                .overlay(Circle().stroke(.green.opacity(0.4), lineWidth: 3))
                            Text("Session Active").font(.system(size: 13, weight: .medium)).foregroundStyle(.green)
                            Spacer()
                            HStack(spacing: 12) {
                                LegendDot(color: .cyan, label: "YOLO")
                                LegendDot(color: .secondary.opacity(0.6), label: "ARKit")
                            }
                        }
                        .padding(.horizontal, 4)
                        .transition(.opacity.combined(with: .move(edge: .top)))

                        GlassCard {
                            VStack(spacing: 0) {
                                SectionHeader(title: "Visualization", icon: "slider.horizontal.3").padding(.bottom, 16)
                                VStack(spacing: 14) {
                                    ToggleRow(icon: "square.grid.3x3.fill", label: "Surface Mesh",
                                              description: "Render reconstructed geometry",
                                              value: $meshManager.showMesh, iconColor: .blue)
                                    Divider().opacity(0.5)
                                    ToggleRow(icon: "cube.transparent", label: "Bounding Boxes",
                                              description: "3D outlines around detected objects",
                                              value: $meshManager.showBoundingBoxes, iconColor: .orange)
                                    Divider().opacity(0.5)
                                    ToggleRow(icon: "tag.fill", label: "Labels",
                                              description: "Classification text overlays",
                                              value: $meshManager.showLabels, iconColor: .purple)
                                    Divider().opacity(0.5)
                                    ToggleRow(icon: "checkerboard.rectangle", label: "Wireframe Mode",
                                              description: "Show mesh edge lines",
                                              value: $meshManager.showWireframe, iconColor: .teal)
                                }
                            }
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))

                        SurfaceFilterPanel(selectedTab: $selectedFilterTab, activeFilters: $activeFilters)
                            .onChange(of: activeFilters) { _, newValue in meshManager.activeFilters = newValue }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // ── Change Detection Button ───────────────────────────────
                    // Navigates to SpatialTrackingContentView (VIP page).
                    // Visible whether or not a scan session is active.
                    NavigationLink {
                        SpatialTrackingContentView()
                            .environment(appModel)
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(.orange.opacity(0.2)).frame(width: 40, height: 40)
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 16, weight: .bold)).foregroundStyle(.orange)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Change Detection")
                                    .font(.system(size: 17, weight: .semibold))
                                Text("Compare scans · track object entropy")
                                    .font(.system(size: 12)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 18).padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(.orange.opacity(0.08))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(.orange.opacity(0.4), lineWidth: 1.5)
                                )
                        )
                    }
                    .buttonStyle(.plain)

                    // ── Pre-session Feature + How To ──────────────────────────
                    if !isSpaceShown {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 16) {
                                SectionHeader(title: "Capabilities", icon: "sparkles")
                                VStack(spacing: 10) {
                                    RMFeatureRow(icon: "square.grid.3x3.fill",          text: "Real-time mesh reconstruction",        color: .blue)
                                    RMFeatureRow(icon: "paintpalette.fill",              text: "ARKit surface classification + colors", color: .purple)
                                    RMFeatureRow(icon: "cube.transparent",               text: "3D bounding boxes per detected object", color: .orange)
                                    RMFeatureRow(icon: "viewfinder.circle",              text: "YOLOv8 object detection (non-ARKit)",   color: .cyan)
                                    RMFeatureRow(icon: "checkmark.shield.fill",          text: "Confidence + stability gating",         color: .green)
                                    RMFeatureRow(icon: "arrow.triangle.2.circlepath",    text: "Change detection vs master mesh",        color: .orange)
                                }
                            }
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))

                        GlassCard {
                            VStack(alignment: .leading, spacing: 14) {
                                SectionHeader(title: "How to Use", icon: "questionmark.circle")
                                VStack(alignment: .leading, spacing: 10) {
                                    HowToStep(number: "1", text: "Press **Start Mapping** to open the immersive space")
                                    HowToStep(number: "2", text: "Look around your room to scan surfaces")
                                    HowToStep(number: "3", text: "YOLO detects objects automatically in real-time")
                                    HowToStep(number: "4", text: "Tap **Change Detection** to compare scans over time")
                                }
                            }
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    Spacer(minLength: 20)
                }
                .padding(.horizontal, 20).padding(.bottom, 24)
            }
            .animation(.easeInOut(duration: 0.3), value: isSpaceShown)
            .toolbar {
                // Inventory button (top-right) — navigates to InventoryView
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        InventoryView().environment(roomState)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "tray.full.fill")
                            Text("\(roomState.detectedObjects.count)")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.cyan)
                        }
                    }
                }
            }

            // ── Post-scan offer: save as master mesh ──────────────────────────
            // Shown after stopping the HybridSpace session.
            .confirmationDialog(
                "Save as Master Mesh?",
                isPresented: $showPostScanOffer,
                titleVisibility: .visible
            ) {
                Button("Save as Master Mesh") {
                    // If a master already exists, wipe it and the compare mesh
                    if appModel.persistenceManager.hasMasterMesh() {
                        appModel.persistenceManager.deleteMasterMesh()
                        appModel.persistenceManager.deleteCompareMesh()
                    }
                    showSaveMasterSheet = true
                }
                Button("Not Now", role: .cancel) {}
            } message: {
                Text("Would you like to save this room scan as the master mesh for change detection? This will replace any existing master and comparison meshes.")
            }

            // ── Save master mesh sheet ────────────────────────────────────────
            // Shown after the user confirms the post-scan offer above.
            .sheet(isPresented: $showSaveMasterSheet) {
                SaveFromRoomMapperSheet(
                    appModel: appModel,
                    meshManager: meshManager,
                    onDismiss: { showSaveMasterSheet = false }
                )
            }
        }
        .task { await ARProvider.shared.start() }
    }
}

// MARK: - Save-from-RoomMapper sheet
// Lets the user name the room and confirm before writing to VIP persistence.

struct SaveFromRoomMapperSheet: View {
    let appModel:    AppModel
    let meshManager: MeshManager
    let onDismiss:   () -> Void

    @Environment(\.dismiss) var dismiss
    @State private var roomName = "Wang 2500"
    @State private var isSaving = false
    @State private var saved    = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {

                // Icon + title
                VStack(spacing: 12) {
                    Image(systemName: saved ? "checkmark.circle.fill" : "camera.viewfinder")
                        .font(.system(size: 64))
                        .foregroundStyle(saved ? .green : .cyan)
                        .animation(.spring(response: 0.4), value: saved)

                    Text(saved ? "Master Mesh Saved!" : "Save as Master Mesh")
                        .font(.largeTitle).fontWeight(.bold)

                    Text(saved
                         ? "You can now scan a comparison and run change detection."
                         : "This scan will become the baseline for future change detection.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if !saved {
                    // Room name field
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Room Name", systemImage: "mappin.circle.fill")
                            .font(.headline).foregroundStyle(.primary)
                        TextField("e.g. Wang 2500", text: $roomName)
                            .textFieldStyle(.roundedBorder).font(.title3)
                    }
                    .padding()
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    // Vertex count preview
                    let stats = meshManager.getMeshStatistics()
                    HStack(spacing: 24) {
                        MeshStatPill(icon: "square.stack.3d.up.fill",
                                     value: "\(stats.count)", label: "Sections")
                        MeshStatPill(icon: "dot.viewfinder",
                                     value: "\(stats.totalVertices)", label: "Vertices")
                        MeshStatPill(icon: "triangle",
                                     value: "\(stats.totalFaces)", label: "Faces")
                    }
                }

                Spacer()

                if !saved {
                    // Action buttons
                    HStack(spacing: 16) {
                        Button(role: .cancel) { onDismiss(); dismiss() } label: {
                            Label("Not Now", systemImage: "xmark").frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered)

                        Button {
                            isSaving = true
                            Task {
                                let mesh = meshManager.captureMasterMesh(roomName: roomName)
                                appModel.persistenceManager.saveMasterMesh(mesh)
                                isSaving = false
                                saved    = true
                            }
                        } label: {
                            if isSaving {
                                HStack(spacing: 8) {
                                    ProgressView().scaleEffect(0.8)
                                    Text("Saving…")
                                }
                                .frame(maxWidth: .infinity)
                            } else {
                                Label("Save Master Mesh", systemImage: "checkmark.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.borderedProminent).tint(.cyan)
                        .disabled(roomName.isEmpty || isSaving)
                    }
                } else {
                    Button { onDismiss(); dismiss() } label: {
                        Label("Done", systemImage: "arrow.right.circle.fill")
                            .font(.title3).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(.green)
                }
            }
            .padding(28)
            .navigationTitle("Master Mesh")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onDismiss(); dismiss() }
                }
            }
        }
    }
}

struct MeshStatPill: View {
    let icon: String; let value: String; let label: String
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(.cyan)
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded))
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 12).padding(.horizontal, 16)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - CameraStatBadge (renamed from StatBadge to avoid conflict with VIPStatBadge)
struct CameraStatBadge: View {
    let icon: String; let value: String; let label: String
    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(.cyan)
            Text(value).font(.system(size: 15, weight: .semibold, design: .rounded))
            Text(label).font(.system(size: 10)).foregroundStyle(.tertiary).tracking(0.3)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview(windowStyle: .automatic) {
    ContentView(meshManager: MeshManager(), appModel: AppModel(), cameraManager: CameraManager())
        .environment(RoomState())
}
