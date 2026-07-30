import ARKit
import SwiftUI

@MainActor
@Observable
class HandGestureManager {
    private let session = ARKitSession()
    private let handTracking = HandTrackingProvider()
    
    // Detected Gesture States
    var isHeartGestureDetected = false  // Start/Stop mesh scanning
    var isPalmUpDetected = false        // Open Inventory page
    var isDeleteGestureDetected = false // Delete mesh (pinch and hold)
    
    // Gesture cooldown to prevent multiple triggers
    private var lastHeartGestureTime: Date?
    private var lastPalmUpTime: Date?
    private var lastDeleteGestureTime: Date?
    private let gestureCooldown: TimeInterval = 2.0 // 2 seconds between gestures
    
    // Pinch tracking for delete gesture
    private var pinchStartTime: Date?
    private let pinchHoldDuration: TimeInterval = 1.5 // Hold pinch for 1.5 seconds
    
    init() {
        print("HandGestureManager initialized")
    }
    
    // Session Management
    
    func startTracking() async {
        guard HandTrackingProvider.isSupported else {
            print("Hand tracking not supported on this device")
            return
        }
        
        do {
            let authorizationResult = await session.requestAuthorization(for: [.handTracking])
            
            guard authorizationResult[.handTracking] == .allowed else {
                print("Hand tracking authorization denied")
                return
            }
            
            print("Hand tracking authorized - starting session")
            try await session.run([handTracking])
            await processHandUpdates()
            
        } catch {
            print("Hand tracking error: \(error)")
        }
    }
    
    func stopTracking() {
        session.stop()
        print("Hand tracking stopped")
    }
    
    //Hand Update Processing
    
    private func processHandUpdates() async {
        for await update in handTracking.anchorUpdates {
            let handAnchor = update.anchor
            
            guard handAnchor.isTracked else { continue }
            
            // Detect gestures
            detectGestures(handAnchor)
        }
    }
    
    //  Gesture Detection
    
    private func detectGestures(_ anchor: HandAnchor) {
        // Reset all gesture flags at start of detection
        isHeartGestureDetected = false
        isPalmUpDetected = false
        isDeleteGestureDetected = false
        
        // Detect each gesture type
        if detectHeartGesture(anchor) {
            triggerHeartGesture()
        }
        
        if detectPalmUpGesture(anchor) {
            triggerPalmUpGesture()
        }
        
        if detectPinchHoldGesture(anchor) {
            triggerDeleteGesture()
        }
    }
    
    // Heart Gesture (Start/Stop Mesh)
    
    private func detectHeartGesture(_ anchor: HandAnchor) -> Bool {
       
        
        //  detect when thumb and index finger are close together
        guard let thumbTip = anchor.handSkeleton?.joint(.thumbTip),
              let indexTip = anchor.handSkeleton?.joint(.indexFingerTip),
              let middleTip = anchor.handSkeleton?.joint(.middleFingerTip),
              thumbTip.isTracked,
              indexTip.isTracked,
              middleTip.isTracked else {
            return false
        }
        
        // Calculate distance between thumb and index finger
        let thumbPos = thumbTip.anchorFromJointTransform.columns.3
        let indexPos = indexTip.anchorFromJointTransform.columns.3
        let middlePos = middleTip.anchorFromJointTransform.columns.3
        
        let thumbToIndex = distance(
            SIMD3(thumbPos.x, thumbPos.y, thumbPos.z),
            SIMD3(indexPos.x, indexPos.y, indexPos.z)
        )
        
        let indexToMiddle = distance(
            SIMD3(indexPos.x, indexPos.y, indexPos.z),
            SIMD3(middlePos.x, middlePos.y, middlePos.z)
        )
        
        // Heart gesture detected when thumb and index are close (< 3cm)
        // but index and middle are separated (> 4cm)
        return thumbToIndex < 0.03 && indexToMiddle > 0.04
    }
    
    private func triggerHeartGesture() {
        guard canTriggerGesture(&lastHeartGestureTime) else { return }
        
        isHeartGestureDetected = true
        print("Heart gesture detected - Toggle mesh scanning")
        
        // Reset the flag after a brief moment to allow SwiftUI to react
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
            isHeartGestureDetected = false
        }
    }
    
    // Palm Up Gesture (Open Inventory)
    
    private func detectPalmUpGesture(_ anchor: HandAnchor) -> Bool {
        
        guard let wrist = anchor.handSkeleton?.joint(.wrist),
              let middleProximal = anchor.handSkeleton?.joint(.middleFingerMetacarpal),
              let middleTip = anchor.handSkeleton?.joint(.middleFingerTip),
              wrist.isTracked,
              middleProximal.isTracked,
              middleTip.isTracked else {
            return false
        }
        
        // Get positions
        let wristPos = wrist.anchorFromJointTransform.columns.3
        let proximalPos = middleProximal.anchorFromJointTransform.columns.3
        let tipPos = middleTip.anchorFromJointTransform.columns.3
        
        // Check if hand is relatively flat (fingers extended upward)
        let wristY = wristPos.y
        let proximalY = proximalPos.y
        let tipY = tipPos.y
        
        // Palm up when wrist is lowest, tip is highest, and they're vertically aligned
        let isFlat = (tipY > proximalY) && (proximalY > wristY)
        let verticalDifference = tipY - wristY
        
        return isFlat && verticalDifference > 0.1 // At least 10cm vertical span
    }
    
    private func triggerPalmUpGesture() {
        guard canTriggerGesture(&lastPalmUpTime) else { return }
        
        isPalmUpDetected = true
        print("Palm up gesture detected - Opening inventory")
        
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            isPalmUpDetected = false
        }
    }
    
    //Pinch Hold Gesture (Delete Mesh)
    
    private func detectPinchHoldGesture(_ anchor: HandAnchor) -> Bool {
        
        guard let thumbTip = anchor.handSkeleton?.joint(.thumbTip),
              let indexTip = anchor.handSkeleton?.joint(.indexFingerTip),
              thumbTip.isTracked,
              indexTip.isTracked else {
            pinchStartTime = nil
            return false
        }
        
        let thumbPos = thumbTip.anchorFromJointTransform.columns.3
        let indexPos = indexTip.anchorFromJointTransform.columns.3
        
        let pinchDistance = distance(
            SIMD3(thumbPos.x, thumbPos.y, thumbPos.z),
            SIMD3(indexPos.x, indexPos.y, indexPos.z)
        )
        
        let isPinching = pinchDistance < 0.02 // Less than 2cm apart
        
        if isPinching {
            // Start tracking pinch time
            if pinchStartTime == nil {
                pinchStartTime = Date()
                print("Pinch started - hold to delete")
            }
            
            // Check if pinch has been held long enough
            if let startTime = pinchStartTime,
               Date().timeIntervalSince(startTime) >= pinchHoldDuration {
                return true
            }
        } else {
            // Reset if pinch is released
            pinchStartTime = nil
        }
        
        return false
    }
    
    private func triggerDeleteGesture() {
        guard canTriggerGesture(&lastDeleteGestureTime) else { return }
        
        isDeleteGestureDetected = true
        pinchStartTime = nil // Reset pinch timer
        print("Delete gesture detected - Confirming mesh deletion")
        
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            isDeleteGestureDetected = false
        }
    }
    
    // Helper Methods
    
    private func canTriggerGesture(_ lastTriggerTime: inout Date?) -> Bool {
        let now = Date()
        
        if let lastTime = lastTriggerTime {
            let timeSinceLastTrigger = now.timeIntervalSince(lastTime)
            if timeSinceLastTrigger < gestureCooldown {
                return false // Still in cooldown period
            }
        }
        
        lastTriggerTime = now
        return true
    }
    
    private func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let diff = a - b
        return sqrt(diff.x * diff.x + diff.y * diff.y + diff.z * diff.z)
    }
}
