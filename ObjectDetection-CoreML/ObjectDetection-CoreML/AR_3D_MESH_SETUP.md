# 3D Mesh & Classification Setup

The app now creates **3D meshes** for detected objects and displays them in **AR space** with classification labels.

## Features

✅ **3D Mesh Generation**: Creates 3D boxes at detected object locations  
✅ **ARKit Integration**: Uses world tracking to map 2D detections to 3D space  
✅ **Classification Labels**: Shows object class and confidence in 3D space  
✅ **Real-time Updates**: Meshes update as objects move or new objects are detected  

## How It Works

1. **YOLO Detection**: Detects objects in 2D camera frames (same as before)
2. **3D Mapping**: Maps 2D detection boxes to 3D world coordinates using:
   - ARKit hit-testing (preferred - uses feature points/planes)
   - Depth estimation fallback (based on object size)
3. **Mesh Creation**: Creates 3D box meshes at detected positions
4. **Label Display**: Shows classification text above each mesh

## Architecture

- **Mesh3DManager**: Manages 3D mesh lifecycle (create/update/remove)
- **ARSCNView**: Renders AR camera feed + SceneKit 3D content
- **ARSession**: Provides camera frames and world tracking

## Requirements

- **Device**: iPhone 6s or newer (ARKit support)
- **iOS**: iOS 11.0+ (for ARKit)
- **Camera Permission**: Already configured in Info.plist

## Usage

1. Run the app on a real iPhone (ARKit doesn't work in Simulator)
2. Point camera at objects
3. YOLO detects objects → 2D boxes appear
4. 3D meshes appear in AR space at detected locations
5. Classification labels float above each mesh

## Customization

### Mesh Appearance

Edit `Mesh3DManager.swift`:
- `meshColor`: Color of mesh boxes
- `meshEdgeColor`: Color of wireframe edges
- `meshSize`: Default size of meshes in meters

### Depth Estimation

The app uses hit-testing first, then falls back to depth estimation. On devices with **LiDAR** (iPhone 12 Pro+), depth is more accurate. You can improve depth estimation in `estimateDepthFromSize()`.

### Mesh Shape

Currently uses boxes (`SCNBox`). You can change to spheres or custom shapes in `createMesh()`:

```swift
// Change to sphere:
let sphere = SCNSphere(radius: CGFloat(meshSize / 2))
let node = SCNNode(geometry: sphere)
```

## Troubleshooting

**No meshes appearing?**
- Make sure ARKit is tracking (move device slowly to initialize)
- Check that YOLO detections are working (2D boxes should appear)
- Try pointing at objects with clear features (corners, edges)

**Meshes in wrong positions?**
- ARKit needs time to build a map of the environment
- Move device slowly in a figure-8 pattern to help tracking
- Ensure good lighting

**Performance issues?**
- Reduce `inferenceEveryNFrames` in ViewController (currently 5)
- Reduce `maxDetections` in YOLODetector (currently 50)
