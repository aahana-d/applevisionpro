# SpatialTrackingApp

A visionOS application for persistent spatial object tracking, room-level change detection, live object recognition, and scan history analysis. Built for lab environments where equipment position compliance needs to be monitored over time.

---

## File List

| File | Role |
|---|---|
| `SpatialTrackingApp.swift` | App entry point, declares Window and ImmersiveSpace scenes |
| `SpatialTrackingContentView.swift` | Home window UI — launch controls, status card, navigation |
| `SpatialTrackingView.swift` | ImmersiveSpace root — RealityView, control panel, orchestrates all managers |
| `EnhancedMeshManager.swift` | ARKit session, SceneReconstructionProvider, live mesh entity management |
| `ObjectDetectionManager.swift` | Vision framework object recognition — runs every 2 s against camera frames |
| `ChangeDetectionEngine.swift` (change_detection_v2.swift) | Mesh comparison, displaced object detection, pose change detection |
| `ChangeHistoryManager.swift` | Persists every scan result to disk, exposes trend analysis and history UI |
| `PersistenceManager.swift` | TrackedObject storage via WorldAnchors, master mesh save/load |
| `SpatialAudioManager.swift` (spatial_audio.swift) | AVAudioEngine spatial pings at displaced object positions |
| `ChangeDetectionResultsView.swift` | Sheet showing mesh metrics, displaced objects, pose changes, recommendations |
| `MasterMeshCaptureView.swift` | Sheet guiding the user through capturing the reference mesh |
| `TrackedObjectsListView.swift` | List of all registered TrackedObjects with position and size |

---

## How the App Works

### Coordinate System

Everything lives in ARKit world space — a right-handed coordinate system where Y is up, established when the ARKit session first starts. All positions stored in `TrackedObject` and `MasterMeshData` are in this coordinate space, which is why WorldAnchors can persist object positions across app sessions: the anchor encodes the transform in a shared world-relative reference frame.

### Session Startup

When the ImmersiveSpace opens, `SpatialTrackingView` fires two concurrent `.task` blocks:

1. **Main task** — starts `EnhancedMeshManager.startSession()`, then `PersistenceManager.startTracking()`, wires `SpatialAudioManager` into `ChangeDetectionEngine`, configures `ObjectDetectionManager` to share the same `ARKitSession`, and starts the 2-second detection timer.
2. **Audio listener task** — runs a `WorldTrackingProvider` in a separate `ARKitSession` polling the device head transform every 0.5 s and forwarding it to `SpatialAudioManager.updateListenerPosition()` so spatial pings are rendered from the correct 3D origin.

### Mesh Scanning

`EnhancedMeshManager` drives a `SceneReconstructionProvider`. Every time ARKit delivers a `MeshAnchor` update, the manager:

- Stores the raw anchor in `meshAnchors[anchor.id]`
- Rebuilds the `ModelEntity` from the anchor's geometry (vertices + triangle indices)
- Stores the camera frame from the update in `latestCameraFrame` for the detection timer

Vertices are extracted from `GeometrySource` using a raw pointer walk that respects the actual stride (ARKit pads SIMD3 buffers to 16 bytes). The resulting `[ModelEntity]` dictionary is passed to `ChangeDetectionEngine` during a scan.

### Master Mesh Capture

`MasterMeshCaptureView` calls `EnhancedMeshManager.captureMasterMesh()`, which iterates all live `MeshAnchor` values and serialises their vertices and face indices into `MasterMeshData`. This struct is then written to the app's Documents directory as `master_mesh.json` by `PersistenceManager.saveMasterMesh()`. The file persists across app restarts.

### Change Detection

When the user taps **Run Detection**, `SpatialTrackingView.runChangeDetection()` runs three passes in sequence:

**1. Mesh comparison** (`ChangeDetectionEngine.detectMeshChanges`)

- Loads the saved `MasterMeshData` from disk
- Calls `extractCurrentVertices()` which samples the 8 bounding-box corners of each live `ModelEntity` in world space (a compile-safe approximation; per-vertex accuracy is possible by passing raw vertices from `captureMasterMesh` directly)
- Builds a `SpatialHash` of master vertices with 10 cm cell size for O(1) nearest-neighbour lookup
- For each current vertex, finds the nearest master vertex and measures displacement
- Vertices displaced more than `meshChangeThreshold` (default 10 cm) are counted
- Changed vertices are clustered into `ChangedRegion` values using a BFS flood-fill
- Returns a `MeshChangeReport` with overall severity, percentage, average/max displacement, and region list

**2. Object displacement detection** (`ChangeDetectionEngine.detectDisplacedObjects`)

- Compares each `TrackedObject` in `PersistenceManager.trackedObjects` against the current `[DetectedObject]` list from `ObjectDetectionManager.currentDetections`
- An object is matched by category and proximity (closest detection of the same category wins)
- If no match is found the object is marked missing (severity: critical)
- If a match is found and displacement exceeds `displacementThreshold` (default 15 cm), a `DisplacedObject` is recorded
- Major/critical displacements trigger `SpatialAudioManager.playMultiplePings()` — staggered 0.5 s apart per object

**3. Pose change detection** (`ChangeDetectionEngine.detectPoseChanges`)

- For each matched object, computes the position delta vector and rotation angle difference (via quaternion inverse multiplication)
- Severity is weighted by both translation and rotation independently
- Results are stored in `changeDetection.poseChanges` and shown in `PoseChangesSection`

After all three passes, `ChangeHistoryManager.record()` is called to persist the result.

### Live Object Recognition

`ObjectDetectionManager` runs continuously on a 2-second timer while the ImmersiveSpace is active. On each tick:

1. `meshManager.latestCameraFrame` is read (captured from the most recent ARKit anchor update)
2. A `VNRecognizeObjectsRequest` (Core ML path) or `VNClassifyImageRequest` (heuristic fallback) is dispatched to a background queue
3. Detection results are filtered by `confidenceThreshold` (default 0.45) and mapped to `ObjectCategory` values via a label-matching table
4. Each result's 2D bounding box centre is projected into 3D world space using approximate camera intrinsics (70° horizontal FOV) at a fixed 1.5 m depth estimate
5. The resulting `[DetectedObject]` array is committed to `objectDetection.currentDetections` on the main actor

**Core ML model:** If you have a custom `.mlmodel` or `.mlpackage` trained on your lab's equipment, add it to the Xcode target and name it `ObjectDetector`. The manager will load it automatically. Without a bundled model, the heuristic fallback uses Apple's general image classifier which can recognise common objects but won't know lab-specific equipment.

### Scan History

Every call to `runChangeDetection()` ends with `ChangeHistoryManager.record()`, which creates a `ChangeHistoryEntry` capturing:

- Timestamp and room name
- All mesh metrics (change percentage, displacement stats, region count)
- Object metrics (displaced count, missing count, pose change count, object names)
- The top 3 changed regions (centre position + vertex count + average displacement)

Entries are stored in `change_history.json` in the app's Documents directory, newest first. The `ChangeHistoryView` sheet (accessible from both the home window and the ImmersiveSpace control panel) shows:

- A summary banner with total scan count, average change percentage, critical scan count, and the most frequently displaced object
- A trend warning if the average change percentage has increased over the last 5 scans
- A filterable list by severity with drill-down to full scan detail
- Swipe-to-delete on individual entries

---

## What Was Added

### Live Object Recognition (ObjectDetectionManager.swift)

Previously, `runChangeDetection()` passed `mockDetections: [DetectedObject] = []` into both `detectDisplacedObjects()` and `detectPoseChanges()`. This meant those two detection passes never actually compared against real objects — they would always report zero displacements regardless of what had moved in the room.

`ObjectDetectionManager` replaces this with a real Vision framework pipeline:

- Runs every 2 seconds automatically while scanning — no user action required
- Uses `VNCoreMLRequest` if a bundled Core ML model named `ObjectDetector` is found in the app bundle, falling back to `VNClassifyImageRequest` with label heuristics if not
- Projects 2D bounding boxes into 3D world positions using camera transform and approximate FOV
- The `currentDetections` array is passed directly into both `detectDisplacedObjects()` and `detectPoseChanges()`, making those functions produce real results for the first time
- The control panel shows a live status indicator: green dot with object count when idle, yellow dot with "Running detection..." during a pass

To add your own Core ML model: train an object detection model in Create ML using photos of your lab equipment, export it as `.mlpackage`, drag it into your Xcode target, and ensure the product name is `ObjectDetector`. The `from(visionLabel:)` extension on `ObjectCategory` maps label strings to categories — extend the dictionary there for any custom labels your model produces.

### Persistent Scan History Log (ChangeHistoryManager.swift)

Previously every scan result existed only in memory for the duration of the session. Closing the app lost all data.

`ChangeHistoryManager` adds:

- Automatic recording after every `runChangeDetection()` call — nothing extra to tap
- Full persistence to `change_history.json` in the Documents directory
- `ChangeHistoryView` accessible from the home window and the ImmersiveSpace control panel, showing all past scans with severity filtering and drill-down detail
- Derived statistics: average change percentage, trend direction (improving/worsening), most frequently displaced object, critical scan count
- A trend warning banner on the home screen if the last 5 scans show increasing change — useful for spotting a compliance problem developing over time
- Swipe-to-delete individual entries and a Clear All action

---

## Setup Checklist

1. Create a new visionOS App project in Xcode 15+
2. Delete `ContentView.swift`, `ImmersiveView.swift`, the default App file, and `ToggleImmersiveSpaceButton.swift`
3. Add all 12 Swift files from this project (including `ObjectDetectionManager.swift` and `ChangeHistoryManager.swift`)
4. Target → Signing & Capabilities → add **World Sensing** capability
5. Target → Info → add key `NSWorldSensingUsageDescription` with a usage string
6. Target → General → confirm `RealityKit`, `ARKit`, `AVFoundation`, and `Vision` are all in Frameworks
7. Optionally drag in an `ObjectDetector.mlpackage` trained on your equipment
8. Build and run on a physical Apple Vision Pro — the simulator cannot generate real mesh data

---

## Running the App

1. Launch the app — the home window shows system status
2. Tap **Start Spatial Tracking** to enter the ImmersiveSpace
3. Walk slowly around the room for 30–60 seconds while looking at walls, floor, and equipment from multiple angles
4. When the mesh statistics show 20+ sections and 5,000+ vertices, tap **Capture Master**
5. Confirm the room name and tap **Capture Now** — the baseline is saved to disk
6. Move or rotate something in the room, then wait 15–30 seconds for ARKit to reprocess the mesh
7. Tap **Run Detection** — the engine runs all three passes and records the result to history
8. The results sheet shows mesh severity, displaced objects (if any TrackedObjects are registered), pose changes, and recommendations
9. Tap **Scan History** to see the logged entry and any trend analysis
