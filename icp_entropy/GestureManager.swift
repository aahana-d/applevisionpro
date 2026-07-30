
import ARKit
import RealityKit
import SwiftUI

@MainActor
@Observable
final class GestureManager {

    // MARK: - Published state

    /// Fires each time a confirmed fist triggers a reposition.
    var menuRepositionTarget: SIMD3<Float>? = nil

    // MARK: - Configuration

    /// How far in front of the user the menu should appear (metres).
    var menuDistance: Float = 0.9      // ≈ 3 feet

    /// How long (seconds) the fist must be held before triggering.
    var fistHoldDuration: TimeInterval = 0.6

    /// Minimum gap (seconds) between successive triggers (debounce).
    var triggerCooldown: TimeInterval  = 1.5

    // MARK: - Private

    private let session = ARKitSession()
    private var handTracking: HandsTrackingProvider?

    /// The timestamp when the current fist gesture started; nil if not fisting.
    private var fistStartTime: Date? = nil
    private var lastTriggerTime: Date = .distantPast
    private var trackingTask: Task<Void, Never>?

    // World-tracking provider so we can read head pose.
    private var worldTracking: WorldTrackingProvider?

    // MARK: - Session control

    func start() async {
        guard HandsTrackingProvider.isSupported else {
            print("GestureManager: HandTracking not supported on this device")
            return
        }

        let hands = HandsTrackingProvider()
        let world = WorldTrackingProvider()
        self.handTracking  = hands
        self.worldTracking = world

        do {
            let auth = await session.requestAuthorization(for: [.handTracking, .worldSensing])
            guard auth[.handTracking] == .allowed else {
                print("GestureManager: hand-tracking permission denied")
                return
            }
            try await session.run([hands, world])
            print("GestureManager: session running")
            startProcessing()
        } catch {
            print("GestureManager: session error \(error)")
        }
    }

    func stop() {
        trackingTask?.cancel()
        trackingTask = nil
        session.stop()
    }

    // MARK: - Gesture processing

    private func startProcessing() {
        trackingTask?.cancel()
        trackingTask = Task { [weak self] in
            guard let self, let hands = self.handTracking else { return }
            for await update in hands.anchorUpdates {
                if Task.isCancelled { break }
                await self.processHandAnchor(update.anchor)
            }
        }
    }

    private func processHandAnchor(_ anchor: HandAnchor) async {
        guard anchor.isTracked else {
            // Hand lost — reset fist timer.
            fistStartTime = nil
            return
        }

        let isFist = detectFist(in: anchor)

        if isFist {
            let now = Date()
            if fistStartTime == nil { fistStartTime = now }

            let held = now.timeIntervalSince(fistStartTime!)
            let sinceLast = now.timeIntervalSince(lastTriggerTime)

            if held >= fistHoldDuration && sinceLast >= triggerCooldown {
                lastTriggerTime = now
                fistStartTime   = nil
                await triggerReposition()
            }
        } else {
            fistStartTime = nil
        }
    }

    // MARK: - Fist detection heuristic

    private func detectFist(in anchor: HandAnchor) -> Bool {
        guard let skeleton = anchor.handSkeleton else { return false }

        // Joint pairs: (tip, mcp) for index, middle, ring, little
        let fingerPairs: [(HandSkeleton.JointName, HandSkeleton.JointName)] = [
            (.indexFingerTip,  .indexFingerMetacarpal),
            (.middleFingerTip, .middleFingerMetacarpal),
            (.ringFingerTip,   .ringFingerMetacarpal),
            (.littleFingerTip, .littleFingerMetacarpal)
        ]

        let wristPos = worldPosition(of: .wrist, in: anchor)

        var curledCount = 0
        for (tip, mcp) in fingerPairs {
            let tipPos = worldPosition(of: tip, in: anchor)
            let mcpPos = worldPosition(of: mcp, in: anchor)
            let tipDist = simd_distance(tipPos, wristPos)
            let mcpDist = simd_distance(mcpPos, wristPos)
            // Tip is "curled" when it is closer to the wrist than its knuckle.
            if tipDist < mcpDist * 1.1 { curledCount += 1 }
        }

        return curledCount >= 3   // Three of four fingers curled = fist
    }

    private func worldPosition(of jointName: HandSkeleton.JointName,
                               in anchor: HandAnchor) -> SIMD3<Float> {
        let joint = anchor.handSkeleton!.joint(jointName)
        // joint.anchorFromJointTransform is relative to the hand anchor.
        // anchor.originFromAnchorTransform converts that to world space.
        let worldMatrix = anchor.originFromAnchorTransform * joint.anchorFromJointTransform
        return SIMD3<Float>(worldMatrix.columns.3.x,
                            worldMatrix.columns.3.y,
                            worldMatrix.columns.3.z)
    }

    // MARK: - Reposition target computation

    private func triggerReposition() async {
        // Compute a point menuDistance metres in front of the user's head.
        guard let world = worldTracking,
              let deviceAnchor = world.queryDeviceAnchor(atTimestamp: CACurrentMediaTime())
        else {
            print("GestureManager: could not read head pose for reposition")
            return
        }

        let headTransform = deviceAnchor.originFromAnchorTransform

        // Forward vector in world space: -Z column of the head transform.
        let forward = SIMD3<Float>(
            -headTransform.columns.2.x,
            -headTransform.columns.2.y,
            -headTransform.columns.2.z
        )

        // Flatten to horizontal so the menu doesn't tilt up/down with head pitch.
        let flatForward = normalize(SIMD3<Float>(forward.x, 0, forward.z))

        let headPos = SIMD3<Float>(
            headTransform.columns.3.x,
            headTransform.columns.3.y,
            headTransform.columns.3.z
        )

        // Place menu at eye level, menuDistance in front.
        let target = headPos + flatForward * menuDistance

        print("GestureManager: fist trigger → menu reposition to \(target)")
        menuRepositionTarget = target
    }
}
