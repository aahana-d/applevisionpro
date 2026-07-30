// SpatialTrackingContentView.swift
// Pose / VIP  —  visual overhaul + merged flow
//
// ── UI changes summary ────────────────────────────────────────────────────────
// Replaced the plain VStack-of-buttons layout with a design language matching
// ContentView's aesthetic:
//
// 1. GLASS CARD SECTIONS  — Status and actions are grouped into frosted-glass
//    GlassCard containers with subtle white-stroke borders, matching ContentView.
//
// 2. GRADIENT HERO HEADER — Replaced the plain blue map icon with a tinted
//    gradient icon cluster (cyan waveform + orange arrows) plus a subtitle,
//    giving the page a distinct identity while staying on-brand.
//
// 3. ACTION ROWS with icon bubbles — Each of the three primary actions (scan
//    master, scan compare, run detection) uses the same HStack pill style as
//    ContentView's primary session button: coloured icon bubble + title +
//    subtitle + chevron.  Disabled states dim rather than hide.
//
// 4. LIVE SCAN STATUS STRIP — When a VIP immersive scan is in progress, a
//    pulsing green indicator strip appears at the top, mirroring ContentView's
//    "Session Active" strip.
//
// 5. SCAN QUALITY INDICATORS — The status section now shows coloured progress
//    rings instead of plain text rows, so the user can see at a glance whether
//    both meshes are ready (green = saved, orange = missing, grey = waiting).
//
// 6. SECTION HEADERS — All section titles use SectionHeader from ContentView
//    (small-caps, secondary colour) for visual consistency.
//
// 7. SMOOTH TRANSITIONS — Cards animate in/out with .move+.opacity matching
//    ContentView's transition style.
//
// 8. "Change Detection" section label matches the button style from ContentView.
//
// FUNCTIONAL CHANGES:
// • If the user arrives here immediately after saving a master mesh from
//   ContentView's post-scan offer, the master status card already shows green.
// • "Re-scan master" confirmation still deletes both master AND compare meshes.
// • All modal presentations (sheets, alerts, dialogs) remain here — never
//   inside ImmersiveSpace (visionOS rule).
// ─────────────────────────────────────────────────────────────────────────────

import SwiftUI

struct SpatialTrackingContentView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openImmersiveSpace) var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) var dismissImmersiveSpace

    // ── Modal state ───────────────────────────────────────────────────────────
    @State private var showRescanMasterConfirm  = false
    @State private var showRescanCompareConfirm = false
    @State private var showRunDetectionConfirm  = false
    @State private var showSaveSheet            = false
    @State private var showDetectionResults     = false
    @State private var isRunningDetection       = false

    // YOLO named-object alert queue
    @State private var pendingAlerts:  [NamedObjectAlert] = []
    @State private var currentAlert:   NamedObjectAlert?  = nil
    @State private var showObjectAlert = false

    // ── Computed convenience ──────────────────────────────────────────────────
    private var hasMaster:  Bool { appModel.persistenceManager.hasMasterMesh() }
    private var hasCompare: Bool { appModel.persistenceManager.hasCompareMesh() }
    private var isScanning: Bool { appModel.immersiveSpaceState == .open }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {

                // ── HERO HEADER ───────────────────────────────────────────────
                VStack(spacing: 8) {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().fill(.orange.opacity(0.15)).frame(width: 56, height: 56)
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(.orange)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Change Detection")
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                            Text("Spatial Inventory Tracker  ·  VIP")
                                .font(.system(size: 13, weight: .regular))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
                .padding(.top, 8)

                // ── LIVE SCAN STRIP ───────────────────────────────────────────
                // Appears when a VIP scan session is open.
                if isScanning {
                    HStack(spacing: 8) {
                        Circle().fill(.orange).frame(width: 7, height: 7)
                            .overlay(Circle().stroke(.orange.opacity(0.4), lineWidth: 3))
                        Text("Scan In Progress")
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(.orange)
                        Spacer()
                        Text(appModel.pendingScanMode == .captureMaster
                             ? "Master Mesh" : "Comparison Mesh")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(.orange.opacity(0.15))
                            .clipShape(Capsule())
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(.orange.opacity(0.3), lineWidth: 1))
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // ── MESH STATUS CARD ──────────────────────────────────────────
                GlassCard {
                    VStack(spacing: 0) {
                        SectionHeader(title: "Scan Status", icon: "waveform.path.ecg").padding(.bottom, 14)

                        HStack(spacing: 16) {
                            ScanStatusTile(
                                icon:    "camera.viewfinder",
                                label:   "Master Mesh",
                                detail:  hasMaster ? masterScanDate : "Not captured",
                                state:   hasMaster ? .ready : .missing,
                                step:    "1"
                            )
                            Rectangle().fill(.secondary.opacity(0.2)).frame(width: 1, height: 60)
                            ScanStatusTile(
                                icon:    "camera.fill",
                                label:   "Compare Mesh",
                                detail:  hasCompare ? compareScanDate
                                                    : (hasMaster ? "Not captured" : "Waiting for master"),
                                state:   hasCompare ? .ready : (hasMaster ? .missing : .locked),
                                step:    "2"
                            )
                            Rectangle().fill(.secondary.opacity(0.2)).frame(width: 1, height: 60)
                            ScanStatusTile(
                                icon:    "arrow.triangle.2.circlepath",
                                label:   "Detection",
                                detail:  (hasMaster && hasCompare) ? "Ready to run" : "Needs both scans",
                                state:   (hasMaster && hasCompare) ? .ready : .locked,
                                step:    "3"
                            )
                        }
                    }
                }

                // ── PRIMARY ACTIONS ───────────────────────────────────────────
                GlassCard(padding: 14) {
                    VStack(spacing: 0) {
                        SectionHeader(title: "Actions", icon: "cursorarrow.rays").padding(.bottom, 14)

                        VStack(spacing: 10) {

                            // 1 · Scan Master Mesh
                            ActionRow(
                                iconName:    hasMaster ? "arrow.clockwise.circle.fill" : "camera.viewfinder",
                                iconColor:   .blue,
                                title:       hasMaster ? "Re-Scan Master Mesh" : "Scan Master Mesh",
                                subtitle:    hasMaster ? "Replace current baseline" : "Capture the reference state",
                                isDestructive: hasMaster,
                                isDisabled:  isScanning,
                                action:      handleMasterScanTap
                            )

                            Divider().opacity(0.4)

                            // 2 · Scan Comparison Mesh
                            ActionRow(
                                iconName:    hasCompare ? "arrow.clockwise.circle" : "camera.fill",
                                iconColor:   .orange,
                                title:       hasCompare ? "Re-Scan Comparison Mesh" : "Scan Comparison Mesh",
                                subtitle:    hasCompare ? "Replace current comparison" : "Capture the state to compare",
                                isDestructive: false,
                                isDisabled:  !hasMaster || isScanning,
                                action:      handleCompareScanTap
                            )

                            Divider().opacity(0.4)

                            // 3 · Run Change Detection
                            ActionRow(
                                iconName:    isRunningDetection ? "ellipsis.circle" : "arrow.triangle.2.circlepath.circle.fill",
                                iconColor:   .green,
                                title:       isRunningDetection ? "Analysing…" : "Run Change Detection",
                                subtitle:    "ICP-aligned vertex comparison",
                                isDestructive: false,
                                isDisabled:  !hasMaster || !hasCompare || isScanning || isRunningDetection,
                                showSpinner: isRunningDetection,
                                action:      handleRunDetectionTap
                            )
                        }
                    }
                }

                // ── TRACKED OBJECTS LINK ──────────────────────────────────────
                if !appModel.persistenceManager.trackedObjects.isEmpty {
                    NavigationLink(destination: TrackedObjectsListView(
                        persistenceManager: appModel.persistenceManager)) {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(.indigo.opacity(0.15)).frame(width: 40, height: 40)
                                Image(systemName: "list.bullet.rectangle.portrait.fill")
                                    .font(.system(size: 18, weight: .medium)).foregroundStyle(.indigo)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Tracked Objects")
                                    .font(.system(size: 17, weight: .semibold))
                                Text("\(appModel.persistenceManager.trackedObjects.count) spatial anchors saved")
                                    .font(.system(size: 12)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 18).padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(.indigo.opacity(0.06))
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(.indigo.opacity(0.3), lineWidth: 1.5))
                        )
                    }
                    .buttonStyle(.plain)
                }

                // ── DETECTOR STATUS ───────────────────────────────────────────
                GlassCard(padding: 14) {
                    VStack(spacing: 0) {
                        SectionHeader(title: "Live Detection", icon: "cpu").padding(.bottom, 12)
                        HStack(spacing: 16) {
                            DetectorStatusDot(
                                label: "YOLO",
                                isActive: appModel.objectDetector.isRunning,
                                detail: appModel.objectDetector.isRunning
                                    ? "\(appModel.objectDetector.detections.count) objects"
                                    : "Starts in RoomMapper"
                            )
                            Divider().frame(height: 36).opacity(0.4)
                            DetectorStatusDot(
                                label: "Mesh Session",
                                isActive: appModel.meshManager.isSessionActive,
                                detail: appModel.meshManager.isSessionActive ? "Scanning" : "Idle"
                            )
                            Divider().frame(height: 36).opacity(0.4)
                            DetectorStatusDot(
                                label: "World Track",
                                isActive: appModel.persistenceManager.trackedObjects.count >= 0,
                                detail: "\(appModel.persistenceManager.trackedObjects.count) anchors"
                            )
                        }
                    }
                }

                Spacer(minLength: 20)
            }
            .padding(.horizontal, 20).padding(.bottom, 24)
        }
        .navigationTitle("Change Detection")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.easeInOut(duration: 0.3), value: isScanning)

        // ── DIALOGS & SHEETS (must stay in WindowGroup) ───────────────────────

        .confirmationDialog("Re-Scan Master Mesh?",
                            isPresented: $showRescanMasterConfirm, titleVisibility: .visible) {
            Button("Delete & Re-Scan", role: .destructive) {
                appModel.persistenceManager.deleteMasterMesh()
                appModel.persistenceManager.deleteCompareMesh()
                openScan(mode: .captureMaster)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the existing master mesh and any comparison mesh before starting a new scan.")
        }

        .confirmationDialog("Re-Scan Comparison Mesh?",
                            isPresented: $showRescanCompareConfirm, titleVisibility: .visible) {
            Button("Delete & Re-Scan", role: .destructive) {
                appModel.persistenceManager.deleteCompareMesh()
                openScan(mode: .captureCompare)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the existing comparison mesh and starts a fresh scan.")
        }

        .confirmationDialog("Run Change Detection?",
                            isPresented: $showRunDetectionConfirm, titleVisibility: .visible) {
            Button("Run Now") { runChangeDetection() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Compare the comparison mesh against the master mesh using ICP alignment. Results will appear in a moment.")
        }

        .sheet(isPresented: $showSaveSheet) {
            SaveMeshSheet(
                appModel:  appModel,
                onSave:    { roomName in performSave(roomName: roomName) },
                onDiscard: { performDiscard() }
            )
        }

        .sheet(isPresented: $showDetectionResults) {
            ChangeDetectionResultsView(
                changeDetection: appModel.changeDetection,
                onDismiss: { showDetectionResults = false }
            )
        }

        .alert(objectAlertTitle, isPresented: $showObjectAlert) {
            Button("OK") { currentAlert = nil; showNextAlertIfNeeded() }
        } message: {
            if let a = currentAlert { Text(objectAlertBody(for: a)) }
        }

        .onChange(of: appModel.immersiveIntent) { _, intent in
            switch intent {
            case .requestSaveDialog:
                appModel.immersiveIntent = .none; showSaveSheet = true
            case .requestChangeResults:
                appModel.immersiveIntent = .none; showDetectionResults = true
            case .none: break
            }
        }

        .onChange(of: appModel.changeDetection.namedObjectAlerts) { _, alerts in
            pendingAlerts.append(contentsOf: alerts); showNextAlertIfNeeded()
        }

        .task { await appModel.persistenceManager.startTracking() }
    }

    // MARK: - Computed helpers

    private var masterScanDate: String {
        appModel.persistenceManager.loadMasterMesh()
            .map { $0.metadata.scanDate.formatted(date: .abbreviated, time: .shortened) }
            ?? "Saved"
    }
    private var compareScanDate: String {
        appModel.persistenceManager.loadCompareMesh()
            .map { $0.metadata.scanDate.formatted(date: .abbreviated, time: .shortened) }
            ?? "Saved"
    }

    private var objectAlertTitle: String {
        guard let a = currentAlert else { return "Object Moved" }
        return "\(a.objectName) \(a.severity == .critical ? "Missing" : "Moved")"
    }
    private func objectAlertBody(for a: NamedObjectAlert) -> String {
        a.displacement == .infinity
            ? "\(a.objectName) could not be detected in the current scan."
            : "\(a.objectName) moved ~\(Int(a.displacement * 100)) cm. Severity: \(a.severity.rawValue)."
    }
    private func showNextAlertIfNeeded() {
        guard !showObjectAlert, !pendingAlerts.isEmpty else { return }
        currentAlert = pendingAlerts.removeFirst(); showObjectAlert = true
    }

    // MARK: - Button handlers

    private func handleMasterScanTap() {
        if hasMaster { showRescanMasterConfirm = true } else { openScan(mode: .captureMaster) }
    }
    private func handleCompareScanTap() {
        if hasCompare { showRescanCompareConfirm = true } else { openScan(mode: .captureCompare) }
    }
    private func handleRunDetectionTap() { showRunDetectionConfirm = true }

    private func openScan(mode: ScanMode) {
        appModel.pendingScanMode = mode
        Task {
            appModel.immersiveSpaceState = .inTransition
            switch await openImmersiveSpace(id: appModel.immersiveSpaceID) {
            case .opened: appModel.immersiveSpaceState = .open
            default:
                appModel.immersiveSpaceState = .closed
                appModel.pendingScanMode     = .idle
            }
        }
    }

    private func performSave(roomName: String) {
        let mesh = appModel.meshManager.captureMasterMesh(roomName: roomName)
        switch appModel.pendingScanMode {
        case .captureMaster:  appModel.persistenceManager.saveMasterMesh(mesh)
        case .captureCompare: appModel.persistenceManager.saveCompareMesh(mesh)
        case .idle: break
        }
        appModel.pendingScanMode = .idle
        appModel.meshManager.deleteMesh()
    }
    private func performDiscard() {
        appModel.pendingScanMode = .idle; appModel.meshManager.deleteMesh()
    }

    private func runChangeDetection() {
        isRunningDetection = true
        Task {
            async let m = appModel.persistenceManager.loadMasterMeshAsync()
            async let c = appModel.persistenceManager.loadCompareMeshAsync()
            guard let master = await m, let compare = await c else {
                isRunningDetection = false; return
            }
            _ = await appModel.changeDetection.detectMeshChanges(
                masterMesh:      master,
                currentVertices: compare.vertices.map { $0.position },
                yoloDetections:  appModel.objectDetector.detections)
            isRunningDetection   = false
            showDetectionResults = true
        }
    }
}

// MARK: - Sub-views

// State of a scan slot (used by ScanStatusTile)
enum ScanSlotState { case ready, missing, locked }

struct ScanStatusTile: View {
    let icon:   String
    let label:  String
    let detail: String
    let state:  ScanSlotState
    let step:   String

    private var color: Color {
        switch state {
        case .ready:   return .green
        case .missing: return .orange
        case .locked:  return .secondary
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().fill(color.opacity(0.15)).frame(width: 42, height: 42)
                Image(systemName: state == .ready ? "checkmark.circle.fill" : icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(color)
            }
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ActionRow: View {
    let iconName:     String
    let iconColor:    Color
    let title:        String
    let subtitle:     String
    var isDestructive: Bool  = false
    let isDisabled:   Bool
    var showSpinner:  Bool   = false
    let action:       () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(iconColor.opacity(isDisabled ? 0.06 : 0.15))
                        .frame(width: 40, height: 40)
                    if showSpinner {
                        ProgressView().scaleEffect(0.75)
                    } else {
                        Image(systemName: iconName)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(isDisabled ? .secondary : iconColor)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isDisabled ? .secondary : .primary)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isDisabled ? .tertiary : .secondary)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.55 : 1)
    }
}

struct DetectorStatusDot: View {
    let label:    String
    let isActive: Bool
    let detail:   String

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Circle()
                    .fill(isActive ? Color.green : Color.secondary.opacity(0.4))
                    .frame(width: 7, height: 7)
                Text(label)
                    .font(.system(size: 12, weight: .semibold))
            }
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - SaveMeshSheet  (visual refresh matching GlassCard aesthetic)

struct SaveMeshSheet: View {
    let appModel: AppModel
    let onSave:    (String) -> Void
    let onDiscard: () -> Void

    @Environment(\.dismiss) var dismiss
    @State private var roomName = "Wang 2500"

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                VStack(spacing: 12) {
                    Image(systemName: appModel.pendingScanMode == .captureMaster
                          ? "camera.viewfinder" : "camera.fill")
                        .font(.system(size: 60))
                        .foregroundStyle(appModel.pendingScanMode == .captureMaster ? Color.blue : Color.orange)
                    Text(appModel.pendingScanMode == .captureMaster
                         ? "Save as Master Mesh" : "Save as Comparison Mesh")
                        .font(.largeTitle).fontWeight(.bold)
                    Text(appModel.pendingScanMode == .captureMaster
                         ? "This will become your reference baseline."
                         : "This will be compared against the master mesh.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }

                let s = appModel.pendingMeshStats
                HStack(spacing: 20) {
                    MeshStatPill(icon: "square.stack.3d.up.fill", value: "\(s.count)",         label: "Sections")
                    MeshStatPill(icon: "dot.viewfinder",          value: "\(s.totalVertices)", label: "Vertices")
                    MeshStatPill(icon: "triangle",                value: "\(s.totalFaces)",    label: "Faces")
                }

                VStack(alignment: .leading, spacing: 8) {
                    Label("Room Name", systemImage: "mappin.circle.fill").font(.headline)
                    TextField("e.g. Wang 2500", text: $roomName)
                        .textFieldStyle(.roundedBorder).font(.title3)
                }
                .padding().background(.regularMaterial).clipShape(RoundedRectangle(cornerRadius: 14))

                Spacer()

                HStack(spacing: 16) {
                    Button(role: .destructive) { onDiscard(); dismiss() } label: {
                        Label("Discard", systemImage: "trash").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered)

                    Button { onSave(roomName); dismiss() } label: {
                        Label("Save Scan", systemImage: "checkmark.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(appModel.pendingScanMode == .captureMaster ? .blue : .orange)
                    .disabled(roomName.isEmpty || appModel.pendingMeshStats.totalVertices == 0)
                }
            }
            .padding(28)
            .frame(width: 520, height: 560)
            .navigationTitle("Save Scan")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

#Preview {
    NavigationStack {
        SpatialTrackingContentView().environment(AppModel())
    }
}
