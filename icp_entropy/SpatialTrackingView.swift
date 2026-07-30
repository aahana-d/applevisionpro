import SwiftUI
import RealityKit
import ARKit

struct SpatialTrackingView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismissImmersiveSpace) var dismissImmersiveSpace

    // ── Local UI state ────────────────────────────────────────────────────────
    @State private var showControlPanel  = true
    @State private var showSaveConfirm   = false
    @State private var showChangeResults = false
    @State private var roomName          = "Wang 2500"

    // Named-object alert queue (YOLO popup)
    @State private var pendingAlerts:  [NamedObjectAlert] = []
    @State private var currentAlert:   NamedObjectAlert?  = nil
    @State private var showObjectAlert = false

    // Convenience accessors
    private var meshManager:     EnhancedMeshManager   { appModel.meshManager }
    private var persistence:     PersistenceManager    { appModel.persistenceManager }
    private var changeDetection: ChangeDetectionEngine { appModel.changeDetection }

    var body: some View {
        ZStack {
            // ── RealityKit scene ──────────────────────────────────────────────
            RealityView { content, attachments in
                content.add(meshManager.rootEntity)

                if let menu = attachments.entity(for: "control_panel") {
                    // Initial position from shared state
                    menu.position = appModel.menuWorldPosition
                    content.add(menu)
                }
            } update: { content, attachments in
                // ── Move menu when appModel.menuWorldPosition changes ─────────
                if let menu = attachments.entity(for: "control_panel") {
                    // Animate smoothly over 0.4 s
                    menu.move(to: Transform(translation: appModel.menuWorldPosition),
                              relativeTo: nil,
                              duration: 0.4,
                              timingFunction: .easeInOut)
                }

                // ── Displacement markers ──────────────────────────────────────
                for entity in content.entities where entity.name == "displacement_marker" {
                    content.remove(entity)
                }
                for displaced in changeDetection.displacedObjects {
                    let marker = createDisplacementMarker(for: displaced)
                    marker.name = "displacement_marker"
                    content.add(marker)
                }
                ghostMarkers(content: content, changes: changeDetection.poseChanges)
            } attachments: {
                Attachment(id: "control_panel") {
                    // The 2D panel rendered as a 3D attachment
                    ImmersiveControlPanel(
                        meshManager:   meshManager,
                        scanMode:      appModel.pendingScanMode,
                        roomName:      $roomName,
                        onSaveAndExit: { showSaveConfirm   = true },
                        onDiscardExit: { discardAndExit()          },
                        onTogglePanel: { showControlPanel.toggle() }
                    )
                    .frame(width: 520)
                    .glassBackgroundEffect()
                }
            }
            .onDisappear {
                meshManager.stopSession()
                persistence.stopTracking()
                appModel.audioManager.stop()
                appModel.gestureManager.stop()
                appModel.objectDetector.stop()
            }
        }

        // ── Start sessions ────────────────────────────────────────────────────
        .task {
            meshManager.deleteMesh()
            await meshManager.startSession()
            await persistence.startTracking()
            changeDetection.setAudioManager(appModel.audioManager)
            // Start gesture recognition
            await appModel.gestureManager.start()
            // Start YOLO camera detector
            await appModel.objectDetector.start()
        }

        // Head position for spatial audio
        .task {
            let wt = WorldTrackingProvider()
            let s  = ARKitSession()
            guard (try? await s.run([wt])) != nil else { return }
            while !Task.isCancelled {
                if meshManager.isSessionActive,
                   let a = wt.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) {
                    let c = a.originFromAnchorTransform.columns.3
                    appModel.audioManager.updateListenerPosition(SIMD3<Float>(c.x, c.y, c.z))
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }

        // ── React to fist gesture → reposition menu ───────────────────────────
        .onChange(of: appModel.gestureManager.menuRepositionTarget) { _, newTarget in
            guard let target = newTarget else { return }
            appModel.menuWorldPosition = target
            // Clear the trigger so a second identical value still fires onChange
            appModel.gestureManager.menuRepositionTarget = nil
        }

        // ── React to YOLO named-object alerts ────────────────────────────────
        .onChange(of: appModel.changeDetection.namedObjectAlerts) { _, alerts in
            pendingAlerts.append(contentsOf: alerts)
            showNextAlertIfNeeded()
        }

        // ── Save confirmation ─────────────────────────────────────────────────
        .confirmationDialog(saveDialogTitle,
                            isPresented: $showSaveConfirm,
                            titleVisibility: .visible) {
            Button("Save & Exit")               { saveAndExit()    }
            Button("Discard & Exit", role: .destructive) { discardAndExit() }
            Button("Cancel", role: .cancel)     {}
        } message: {
            Text(saveDialogMessage)
        }

        // ── Named-object displacement popup ───────────────────────────────────
        .alert(objectAlertTitle, isPresented: $showObjectAlert) {
            Button("OK") {
                currentAlert = nil
                showNextAlertIfNeeded()
            }
        } message: {
            if let a = currentAlert {
                Text(objectAlertBody(for: a))
            }
        }

        // ── Change Detection Results sheet ────────────────────────────────────
        .sheet(isPresented: $showChangeResults) {
            ChangeDetectionResultsView(
                changeDetection: changeDetection,
                onDismiss: { showChangeResults = false })
        }
    }

    // MARK: - Alert helpers

    private var objectAlertTitle: String {
        guard let a = currentAlert else { return "Object Moved" }
        return "\(a.objectName) \(a.severity == .critical ? "Missing" : "Moved")"
    }

    private func objectAlertBody(for alert: NamedObjectAlert) -> String {
        if alert.displacement == .infinity {
            return "\(alert.objectName) could not be detected in the current scan."
        }
        let cm = Int(alert.displacement * 100)
        return "\(alert.objectName) has moved approximately \(cm) cm from its reference position. Severity: \(alert.severity.rawValue)."
    }

    private func showNextAlertIfNeeded() {
        guard !showObjectAlert, !pendingAlerts.isEmpty else { return }
        currentAlert   = pendingAlerts.removeFirst()
        showObjectAlert = true
    }

    // MARK: - Computed helpers

    private var saveDialogTitle: String {
        switch appModel.pendingScanMode {
        case .captureMaster:  return "Save as Master Mesh?"
        case .captureCompare: return "Save as Comparison Mesh?"
        case .idle:           return "Save Scan?"
        }
    }

    private var saveDialogMessage: String {
        let s = meshManager.getMeshStatistics()
        return "Scan has \(s.totalVertices) vertices across \(s.count) sections."
    }

    // MARK: - Save / Discard

    private func saveAndExit() {
        let mesh = meshManager.captureMasterMesh(roomName: roomName)
        switch appModel.pendingScanMode {
        case .captureMaster:  persistence.saveMasterMesh(mesh)
        case .captureCompare: persistence.saveCompareMesh(mesh)
        case .idle: break
        }
        appModel.pendingScanMode = .idle
        meshManager.deleteMesh()
        Task { await dismissImmersiveSpace(); appModel.immersiveSpaceState = .closed }
    }

    private func discardAndExit() {
        appModel.pendingScanMode = .idle
        meshManager.deleteMesh()
        Task { await dismissImmersiveSpace(); appModel.immersiveSpaceState = .closed }
    }

    // MARK: - 3D Markers

    private func createDisplacementMarker(for displaced: DisplacedObject) -> Entity {
        let root = Entity()
        let orig = ModelEntity(
            mesh: .generateSphere(radius: 0.05),
            materials: [SimpleMaterial(color: .red.withAlphaComponent(0.5), isMetallic: false)])
        orig.transform = Transform(translation: displaced.originalObject.position)
        root.addChild(orig)
        if let cur = displaced.currentPosition {
            root.addChild(createArrow(from: displaced.originalObject.position,
                                      to: cur, color: displaced.severity.uiColor))
        }
        return root
    }

    private func createArrow(from: SIMD3<Float>, to: SIMD3<Float>, color: UIColor) -> Entity {
        let entity = Entity()
        let dir    = to - from
        let len    = simd_length(dir)
        guard len > 0.001 else { return entity }
        let cyl = ModelEntity(
            mesh: .generateCylinder(height: len, radius: 0.01),
            materials: [SimpleMaterial(color: color, isMetallic: false)])
        cyl.position = (from + to) / 2
        let up  = SIMD3<Float>(0,1,0)
        let n   = normalize(dir)
        let d   = dot(up, n)
        if abs(d) < 0.9999 {
            cyl.orientation = simd_quatf(angle: acos(d), axis: normalize(cross(up, n)))
        }
        entity.addChild(cyl)
        return entity
    }

    private func ghostMarkers(content: RealityViewContent, changes: [PoseDisplacement]) {
        for change in changes {
            let id    = "ghost_\(change.object.id)"
            let ghost = content.entities.first { $0.name == id } ?? Entity()
            ghost.name        = id
            ghost.position    = change.object.position
            ghost.orientation = change.object.orientation
            let color    = change.isAligned ? UIColor.green : UIColor.systemOrange
            let material = UnlitMaterial(color: color.withAlphaComponent(0.3))
            let model    = ModelEntity(
                mesh: MeshResource.generateBox(size: change.object.boundingBox.extent),
                materials: [material])
            ghost.children.removeAll(); ghost.addChild(model)
            if ghost.parent == nil { content.add(ghost) }
        }
    }
}

// MARK: - Immersive Control Panel  (same as before, kept here for colocation)

struct ImmersiveControlPanel: View {
    @Bindable var meshManager: EnhancedMeshManager
    let scanMode: ScanMode
    @Binding var roomName: String
    let onSaveAndExit:  () -> Void
    let onDiscardExit:  () -> Void
    let onTogglePanel:  () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(panelTitle).font(.title3).fontWeight(.semibold)
                    Text("Make a fist to move this panel")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(meshManager.isSessionActive ? Color.green : Color.red)
                        .frame(width: 10, height: 10)
                    Text(meshManager.isSessionActive ? "Scanning" : "Inactive")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                Text("Room:").font(.subheadline).foregroundStyle(.secondary)
                TextField("Room name", text: $roomName).textFieldStyle(.roundedBorder)
            }
            if meshManager.isSessionActive {
                let s = meshManager.getMeshStatistics()
                HStack(spacing: 20) {
                    StatBadge(value: "\(s.count)",         label: "Meshes")
                    StatBadge(value: "\(s.totalVertices)", label: "Vertices")
                    StatBadge(value: "\(s.totalFaces)",    label: "Faces")
                }
            }
            Divider()
            HStack(spacing: 12) {
                Button { meshManager.showWireframe.toggle() } label: {
                    Label(meshManager.showWireframe ? "Wireframe" : "Solid",
                          systemImage: "cube.transparent").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered)

                Button(role: .destructive, action: onDiscardExit) {
                    Label("Discard & Exit", systemImage: "xmark.circle").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered)

                Button(action: onSaveAndExit) {
                    Label("Save & Exit", systemImage: "checkmark.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(scanMode == .captureMaster ? .blue : .orange)
                .disabled(meshManager.getMeshStatistics().totalVertices == 0)
            }
        }
        .padding()
    }

    private var panelTitle: String {
        switch scanMode {
        case .captureMaster:  return "Capturing Master Mesh"
        case .captureCompare: return "Capturing Comparison Mesh"
        case .idle:           return "Spatial Scanning"
        }
    }
}

struct StatBadge: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.headline)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

#Preview(immersionStyle: .full) {
    SpatialTrackingView().environment(AppModel())
}
