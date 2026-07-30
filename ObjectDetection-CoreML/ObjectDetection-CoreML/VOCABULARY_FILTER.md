# Vocabulary Filter & Shape-Fitting Meshes

## Changes Made

### ✅ Removed 2D Bounding Boxes
- The `DetectionOverlayView` (green 2D boxes) has been removed
- Only 3D meshes are displayed now

### ✅ Vocabulary Filtering
- Added `allowedClasses` parameter to `YOLODetector`
- Only objects in the whitelist will be detected and shown
- Default whitelist in `ViewController.swift` includes common objects

### ✅ Shape-Fitting Meshes
- Meshes now match the actual size and shape of detected objects
- Uses detection box dimensions to calculate 3D size
- Different shapes for different object types:
  - **Spheres** for round objects (balls, apples, bottles, etc.)
  - **Boxes** for rectangular objects (laptops, books, etc.)

## Customizing the Vocabulary

Edit `allowedObjectClasses` in `ViewController.swift`:

```swift
private let allowedObjectClasses: Set<String> = [
    "person", "bicycle", "car", "motorcycle", "bus", "truck",
    "bottle", "cup", "bowl", "banana", "apple", "sandwich", "pizza",
    "laptop", "mouse", "keyboard", "cell phone", "book", "clock"
]
```

**To allow all objects**, change the detector initialization:
```swift
private lazy var detector: YOLODetector = {
    YOLODetector(modelName: "yolov8s-world", allowedClasses: nil)
}()
```

## Available COCO Classes

Full list of 80 COCO classes:
- **People**: person
- **Vehicles**: bicycle, car, motorcycle, airplane, bus, train, truck, boat
- **Traffic**: traffic light, fire hydrant, stop sign, parking meter
- **Furniture**: bench, chair, couch, bed, dining table, toilet
- **Electronics**: tv, laptop, mouse, remote, keyboard, cell phone, microwave, oven, toaster
- **Food**: bottle, wine glass, cup, fork, knife, spoon, bowl, banana, apple, sandwich, orange, broccoli, carrot, hot dog, pizza, donut, cake
- **Animals**: bird, cat, dog, horse, sheep, cow, elephant, bear, zebra, giraffe
- **Sports**: frisbee, skis, snowboard, sports ball, kite, baseball bat, baseball glove, skateboard, surfboard, tennis racket
- **Accessories**: backpack, umbrella, handbag, tie, suitcase
- **Other**: potted plant, sink, refrigerator, book, clock, vase, scissors, teddy bear, hair drier, toothbrush

## Shape Detection

Round objects automatically get sphere meshes. To add more round objects, edit `isRoundObject()` in `Mesh3DManager.swift`:

```swift
private func isRoundObject(label: String) -> Bool {
    let roundObjects: Set<String> = [
        "ball", "sports ball", "apple", "orange", "banana", "donut",
        "bottle", "wine glass", "cup", "bowl", "clock", "vase"
    ]
    return roundObjects.contains(label.lowercased())
}
```
