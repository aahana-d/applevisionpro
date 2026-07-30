# Adding a YOLO Model to the App

The app looks for a Core ML model named **YOLOv8** (either `YOLOv8.mlmodel` or `YOLOv8.mlpackage`).

## Option 1: Export YOLOv8 with Ultralytics (Python)

1. Install Ultralytics: `pip install ultralytics`
2. Export to Core ML:

   ```bash
   yolo export model=yolov8n.pt format=coreml
   ```

3. In the export folder you’ll get `yolov8n.mlpackage` (or `.mlmodel`). Rename it to **YOLOv8** (so the file is `YOLOv8.mlpackage` or `YOLOv8.mlmodel`).
4. In Xcode, drag **YOLOv8.mlpackage** (or **YOLOv8.mlmodel**) into the **ObjectDetection-CoreML** group and check **Copy items if needed** and your app target.

Xcode will compile it to `.mlmodelc` at build time. Run the app on your phone; the camera feed will show bounding boxes when objects are detected.

## Option 2: Use a different model name

If your model has another name (e.g. `YOLOWorld`), change the initializer in `ViewController.swift`:

```swift
private let detector = YOLODetector(modelName: "YOLOWorld")
```

## Model output format

The detector expects a YOLO-style output tensor of shape **(1, 84, 8400)** or **(1, 8400, 84)** (4 box values + 80 class scores per prediction). If your model uses a different output shape or different number of classes, you’ll need to adjust the parsing in `YOLODetector.swift` and the `cocoLabels` array.
