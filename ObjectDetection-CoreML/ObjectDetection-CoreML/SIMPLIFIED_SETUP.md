# Simplified 3D Mesh Detection

## How It Works

The app now creates **3D meshes only when you center an object in the camera view for 2+ seconds**.

### Flow:
1. **YOLO detects objects** in the camera feed
2. **CenteredObjectTracker** checks if any detection is near the center of the screen
3. **Timer starts** when an object is centered
4. **After 2 seconds**, a 3D mesh is created at that object's location
5. **Meshes persist** once created (even if you move the camera away)

## Features

✅ **Simple interaction**: Just point and hold for 2 seconds  
✅ **Shape-fitting meshes**: Meshes match object size and shape  
✅ **No vocabulary filtering**: Detects all YOLO classes  
✅ **Clean UI**: No 2D bounding boxes, only 3D meshes  

## Usage

1. Point your camera at an object
2. Center it in the view (roughly middle of screen)
3. Hold steady for **2 seconds**
4. A 3D mesh will appear at the object's location
5. Move to another object and repeat

## Customization

### Change the hold duration
Edit `requiredDuration` in `CenteredObjectTracker.swift`:
```swift
private let requiredDuration: TimeInterval = 2.0 // Change to 3.0, 1.5, etc.
```

### Adjust center threshold
Edit `centerThreshold` in `CenteredObjectTracker.swift`:
```swift
private let centerThreshold: CGFloat = 0.15 // Larger = more forgiving (0.0-0.5)
```

### Change mesh appearance
Edit colors/sizes in `Mesh3DManager.swift`:
```swift
private let meshColor = UIColor.systemBlue.withAlphaComponent(0.6)
private let meshEdgeColor = UIColor.systemBlue
```

## Architecture

- **CenteredObjectTracker**: Tracks objects in center view, manages 2-second timer
- **Mesh3DManager**: Creates and manages 3D meshes (only for objects ready after 2s)
- **YOLODetector**: Detects objects (no filtering)
- **ViewController**: Coordinates everything

## Notes

- Meshes are created once and persist
- If you want to remove meshes, restart the app
- The center detection uses a threshold (~15% from screen center)
- Works best with stable camera (hold phone steady)
