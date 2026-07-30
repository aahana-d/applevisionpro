
import SwiftUI
import RealityKit

/// Describes what the immersive session was opened to do.
enum ScanMode {
    case captureMaster      // Record a new master baseline
    case captureCompare     // Record a scan to compare against master
    case idle
}

@MainActor
@Observable
class AppModel {
    let immersiveSpaceID = "ImmersiveSpace"

    enum ImmersiveSpaceState { case closed, inTransition, open }
    var immersiveSpaceState = ImmersiveSpaceState.closed

    // ── Shared managers ───────────────────────────────────────────────────────
    let persistenceManager = PersistenceManager()
    let meshManager        = EnhancedMeshManager()
    let changeDetection    = ChangeDetectionEngine()
    let audioManager       = SpatialAudioManager()
    let gestureManager     = GestureManager()          
    let objectDetector     = YOLOObjectDetector()       

    // ── Scan-mode intent ──────────────────────────────────────────────────────
    var pendingScanMode: ScanMode = .idle

    // ── Menu spatial state ────────────────────────────────────────────────────
    /// World-space position of the floating control panel.
    /// Starts 0.9 m in front of the origin (typical launch position).
    /// Updated live by GestureManager when a fist is detected.
    var menuWorldPosition: SIMD3<Float> = SIMD3<Float>(0, 1.5, -0.9)

    init() {
        changeDetection.setAudioManager(audioManager)
    }
}
