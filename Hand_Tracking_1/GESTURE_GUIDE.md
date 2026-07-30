### Hand Skeleton Structure

```
Hand Joints:
├── Wrist
├── Thumb (4 joints)
│   ├── thumbKnuckle
│   ├── thumbIntermediateBase
│   ├── thumbIntermediateTip
│   └── thumbTip
├── Index Finger (4 joints)
│   ├── indexFingerMetacarpal
│   ├── indexFingerKnuckle
│   ├── indexFingerIntermediateBase
│   └── indexFingerTip
├── Middle Finger (4 joints)
├── Ring Finger (4 joints)
└── Little Finger (4 joints)
```

### Accessing Joint Data

```swift
// Get a specific joint
guard let thumbTip = anchor.handSkeleton?.joint(.thumbTip),
      thumbTip.isTracked else {
    return false
}

// Get joint position in 3D space
let position = thumbTip.anchorFromJointTransform.columns.3
let pos3D = SIMD3<Float>(position.x, position.y, position.z)
```

## Heart Gesture (Start/Stop Scanning)

### Concept
Touch thumb and index finger together while keeping other fingers extended.

### Detection Logic

```swift
private func detectHeartGesture(_ anchor: HandAnchor) -> Bool {
    // 1. Get required joints
    guard let thumbTip = anchor.handSkeleton?.joint(.thumbTip),
          let indexTip = anchor.handSkeleton?.joint(.indexFingerTip),
          let middleTip = anchor.handSkeleton?.joint(.middleFingerTip),
          thumbTip.isTracked,
          indexTip.isTracked,
          middleTip.isTracked else {
        return false
    }
    
    // 2. Extract 3D positions
    let thumbPos = thumbTip.anchorFromJointTransform.columns.3
    let indexPos = indexTip.anchorFromJointTransform.columns.3
    let middlePos = middleTip.anchorFromJointTransform.columns.3
    
    // 3. Calculate distances
    let thumbToIndex = distance(
        SIMD3(thumbPos.x, thumbPos.y, thumbPos.z),
        SIMD3(indexPos.x, indexPos.y, indexPos.z)
    )
    
    let indexToMiddle = distance(
        SIMD3(indexPos.x, indexPos.y, indexPos.z),
        SIMD3(middlePos.x, middlePos.y, middlePos.z)
    )
    
    // 4. Check conditions
    // Thumb and index close (touching): < 3cm
    // Index and middle separated (extended): > 4cm
    return thumbToIndex < 0.03 && indexToMiddle > 0.04
}
```

### Customization Tips

**Make it more sensitive:**
```swift
return thumbToIndex < 0.04 && indexToMiddle > 0.03
```

**Make it less sensitive:**
```swift
return thumbToIndex < 0.02 && indexToMiddle > 0.05
```

**Require both hands for safety:**
```swift
private func detectHeartGesture(
    _ leftAnchor: HandAnchor, 
    _ rightAnchor: HandAnchor
) -> Bool {
    // Detect on both hands simultaneously
    let leftHeart = detectSingleHandHeart(leftAnchor)
    let rightHeart = detectSingleHandHeart(rightAnchor)
    return leftHeart && rightHeart
}
```

## Palm Up Gesture (Open Inventory)

### Concept
Hold hand flat with palm facing upward (like holding a tray).

### Detection Logic

```swift
private func detectPalmUpGesture(_ anchor: HandAnchor) -> Bool {
    // 1. Get key joints
    guard let wrist = anchor.handSkeleton?.joint(.wrist),
          let middleProximal = anchor.handSkeleton?.joint(.middleFingerMetacarpal),
          let middleTip = anchor.handSkeleton?.joint(.middleFingerTip),
          wrist.isTracked,
          middleProximal.isTracked,
          middleTip.isTracked else {
        return false
    }
    
    // 2. Extract Y-coordinates (vertical axis)
    let wristY = wrist.anchorFromJointTransform.columns.3.y
    let proximalY = middleProximal.anchorFromJointTransform.columns.3.y
    let tipY = middleTip.anchorFromJointTransform.columns.3.y
    
    // 3. Check vertical progression
    // Wrist lowest, proximal middle, tip highest
    let isFlat = (tipY > proximalY) && (proximalY > wristY)
    let verticalSpan = tipY - wristY
    
    // 4. Require at least 10cm vertical span
    return isFlat && verticalSpan > 0.1
}
```

### Check Palm Orientation

```swift
private func detectPalmUpGesture(_ anchor: HandAnchor) -> Bool {
    // ... existing checks ...
    
    // Additionally check palm normal vector
    // (more accurate but more complex)
    let palmNormal = calculatePalmNormal(anchor)
    let upVector = SIMD3<Float>(0, 1, 0) // World up
    
    let dotProduct = dot(palmNormal, upVector)
    let isPalmUp = dotProduct > 0.8 // 0.8 = roughly 36° tolerance
    
    return isFlat && verticalSpan > 0.1 && isPalmUp
}

private func calculatePalmNormal(_ anchor: HandAnchor) -> SIMD3<Float> {
    // Use wrist, index metacarpal, and pinky metacarpal
    // to define a plane, then calculate its normal
    // (Left as exercise - requires cross product)
    return SIMD3<Float>(0, 1, 0) // Placeholder
}
```

## Pinch Hold Gesture (Delete Mesh)

### Concept
Pinch thumb and index finger together and hold for 1.5 seconds.

### Detection Logic

```swift
private var pinchStartTime: Date?
private let pinchHoldDuration: TimeInterval = 1.5

private func detectPinchHoldGesture(_ anchor: HandAnchor) -> Bool {
    // 1. Get fingertips
    guard let thumbTip = anchor.handSkeleton?.joint(.thumbTip),
          let indexTip = anchor.handSkeleton?.joint(.indexFingerTip),
          thumbTip.isTracked,
          indexTip.isTracked else {
        pinchStartTime = nil
        return false
    }
    
    // 2. Calculate distance
    let thumbPos = thumbTip.anchorFromJointTransform.columns.3
    let indexPos = indexTip.anchorFromJointTransform.columns.3
    
    let pinchDistance = distance(
        SIMD3(thumbPos.x, thumbPos.y, thumbPos.z),
        SIMD3(indexPos.x, indexPos.y, indexPos.z)
    )
    
    let isPinching = pinchDistance < 0.02 // < 2cm
    
    // 3. Track pinch duration
    if isPinching {
        if pinchStartTime == nil {
            pinchStartTime = Date()
            print("Pinch started - hold to delete")
        }
        
        // Check if held long enough
        if let startTime = pinchStartTime,
           Date().timeIntervalSince(startTime) >= pinchHoldDuration {
            return true // Trigger delete
        }
    } else {
        pinchStartTime = nil // Reset if released
    }
    
    return false
}
```

### Adding Visual Feedback

```swift
// In RoomMappingView
@State private var pinchProgress: Double = 0.0

// Update progress based on gesture manager
.onChange(of: gestureManager.pinchProgress) { _, progress in
    pinchProgress = progress
}

// Show progress indicator
if pinchProgress > 0 {
    VStack {
        ProgressView(value: pinchProgress)
            .progressViewStyle(.linear)
            .frame(width: 200)
        Text("Hold to delete: \(Int(pinchProgress * 100))%")
    }
}
```

## Gesture Cooldown System

### Purpose
Prevent accidental multiple triggers when user holds gesture.

### Implementation

```swift
private var lastHeartGestureTime: Date?
private let gestureCooldown: TimeInterval = 2.0

private func canTriggerGesture(_ lastTriggerTime: inout Date?) -> Bool {
    let now = Date()
    
    if let lastTime = lastTriggerTime {
        let timeSinceLastTrigger = now.timeIntervalSince(lastTime)
        if timeSinceLastTrigger < gestureCooldown {
            return false // Still in cooldown
        }
    }
    
    lastTriggerTime = now
    return true
}

private func triggerHeartGesture() {
    guard canTriggerGesture(&lastHeartGestureTime) else { return }
    
    isHeartGestureDetected = true
    print("Heart gesture triggered")
    
    // Reset flag after brief delay
    Task {
        try? await Task.sleep(nanoseconds: 100_000_000)
        isHeartGestureDetected = false
    }
}
```

### Distance Calculation

```swift
private func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
    let diff = a - b
    return sqrt(diff.x * diff.x + diff.y * diff.y + diff.z * diff.z)
}

// Alternative using simd_distance (faster)
private func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
    return simd_distance(a, b)
}
```

### Angle Between Vectors

```swift
private func angleBetween(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
    let dotProd = dot(normalize(a), normalize(b))
    return acos(dotProd) // Returns radians
}

// Convert to degrees
let degrees = angleBetween(v1, v2) * 180.0 / .pi
```

### Finger Extension Check

```swift
private func isFingerExtended(
    _ anchor: HandAnchor,
    finger: HandSkeleton.JointName
) -> Bool {
    // Check if fingertip is far from palm
    guard let tip = anchor.handSkeleton?.joint(finger),
          let palm = anchor.handSkeleton?.joint(.middleFingerMetacarpal) else {
        return false
    }
    
    let tipPos = tip.anchorFromJointTransform.columns.3
    let palmPos = palm.anchorFromJointTransform.columns.3
    
    let dist = distance(
        SIMD3(tipPos.x, tipPos.y, tipPos.z),
        SIMD3(palmPos.x, palmPos.y, palmPos.z)
    )
    
    return dist > 0.08 // > 8cm = extended
}
```

### Peace Sign (Two Fingers Up)

```swift
private func detectPeaceSign(_ anchor: HandAnchor) -> Bool {
    let indexExtended = isFingerExtended(anchor, finger: .indexFingerTip)
    let middleExtended = isFingerExtended(anchor, finger: .middleFingerTip)
    let ringExtended = isFingerExtended(anchor, finger: .ringFingerTip)
    
    return indexExtended && middleExtended && !ringExtended
}
```

### Fist (All Fingers Closed)

```swift
private func detectFist(_ anchor: HandAnchor) -> Bool {
    let fingers: [HandSkeleton.JointName] = [
        .indexFingerTip,
        .middleFingerTip,
        .ringFingerTip,
        .littleFingerTip
    ]
    
    return fingers.allSatisfy { !isFingerExtended(anchor, finger: $0) }
}
```

### Pointing (Index Extended, Others Closed)

```swift
private func detectPointing(_ anchor: HandAnchor) -> Bool {
    let indexExtended = isFingerExtended(anchor, finger: .indexFingerTip)
    let middleClosed = !isFingerExtended(anchor, finger: .middleFingerTip)
    let ringClosed = !isFingerExtended(anchor, finger: .ringFingerTip)
    
    return indexExtended && middleClosed && ringClosed
}
```


### Visualize Joint Positions

```swift
// Add to RealityView
for joint in anchor.handSkeleton?.allJoints ?? [] {
    let sphere = ModelEntity(
        mesh: .generateSphere(radius: 0.005),
        materials: [SimpleMaterial(color: .red, isMetallic: false)]
    )
    sphere.transform = Transform(matrix: joint.anchorFromJointTransform)
    content.add(sphere)
}
```

### Log Distances

```swift
print("Thumb-Index: \(thumbToIndex)m")
print("Index-Middle: \(indexToMiddle)m")
print("Expected: <0.03m and >0.04m")
```

### Test with UI Feedback

```swift
// In RoomMappingView
Text("Thumb-Index: \(String(format: "%.3f", distance))m")
Text("Gesture Active: \(gestureActive ? "YES" : "NO")")
```


### Throttle Gesture Detection

```swift
private var lastGestureCheckTime: Date?
private let gestureCheckInterval: TimeInterval = 0.1 // 100ms

private func shouldCheckGesture() -> Bool {
    let now = Date()
    
    if let lastCheck = lastGestureCheckTime {
        let elapsed = now.timeIntervalSince(lastCheck)
        if elapsed < gestureCheckInterval {
            return false
        }
    }
    
    lastGestureCheckTime = now
    return true
}
```

### Cache Joint Positions

```swift
struct CachedHandData {
    let thumbTip: SIMD3<Float>
    let indexTip: SIMD3<Float>
    let middleTip: SIMD3<Float>
    let timestamp: Date
}

private var cachedData: CachedHandData?
```

---
