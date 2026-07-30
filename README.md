# Spatial Inventory

## Overview

Spatial Inventory is an augmented reality inventory management system developed for the Apple Vision Pro as part of Purdue University's Vertically Integrated Projects (VIP) program. The project combines spatial computing, computer vision, and 3D reconstruction to create a persistent digital representation of indoor environments while automatically detecting, tracking, and managing physical assets.

The long-term goal is to enable users to scan indoor spaces such as laboratories, warehouses, and department stores and maintain an up-to-date, searchable inventory that reflects changes in the physical environment in real time.

---

## Project Objectives

The primary goals of the project are to:

- Create persistent 3D maps of indoor environments using Apple Vision Pro.
- Automatically detect and classify common indoor objects using computer vision.
- Maintain a searchable inventory of tracked assets.
- Detect additions, removals, and movement of objects over time.
- Optimize spatial reconstruction for wearable hardware while maintaining high accuracy.
- Provide an intuitive augmented reality interface using natural hand gestures.

---

## Current Status

The current stage of the project focuses on building the core spatial mapping and inventory management framework.

Completed and ongoing work includes:

- Real-time 3D room reconstruction
- Persistent spatial mapping
- YOLO-based object detection
- Object localization within reconstructed environments
- Searchable inventory generation
- Real-time object tracking and status updates
- Geometry optimization using voxel downsampling
- Apple Vision Pro user interaction through visionOS hand gestures

Future work will expand the object recognition capabilities, improve tracking robustness, and introduce collaborative multi-user experiences.

---

## Current Features

### Spatial Mapping
- Real-time room reconstruction
- Persistent world mapping
- Dynamic mesh reconstruction
- Optimized geometry processing

### Computer Vision
- YOLO object detection
- Object classification
- Spatial localization
- Confidence scoring

### Inventory Management
- Searchable inventory
- Asset tracking
- Object status updates
- Category filtering

### User Interaction
- Natural hand gesture interaction
- Spatial visualization through Apple Vision Pro
- Real-time inventory updates

---

## Planned Workflow

1. User scans an indoor environment using Apple Vision Pro.
2. ARKit and RealityKit generate a persistent 3D spatial map.
3. Camera frames are processed through the computer vision pipeline.
4. YOLO identifies and classifies visible objects.
5. Detected objects are localized within the reconstructed environment.
6. Object metadata is stored in the inventory system.
7. The application continuously monitors the environment for object movement, additions, or removals.
8. Inventory updates are reflected in real time and presented through the augmented reality interface.

---

## Technology Stack

### Hardware
- Apple Vision Pro

### Software
- Swift
- visionOS
- RealityKit
- ARKit

### Computer Vision
- YOLO object detection
- Spatial localization
- Dynamic mesh reconstruction

### Backend Systems
- Inventory management
- Asset tracking pipeline
- Confidence scoring
- Real-time synchronization

---

## Repository Structure

```
/
├── VisionProApp/      # Apple Vision Pro application
├── ComputerVision/    # Object detection and tracking
├── SpatialMapping/    # ARKit and RealityKit functionality
├── Inventory/         # Asset management and search
├── Docs/              # Project documentation
├── Assets/            # Images and figures
└── README.md
```

---

## Results

Current testing has demonstrated:

- Centimeter-level object placement accuracy
- Approximately 90% object classification accuracy
- Reliable detection of object displacements greater than 15 cm
- Stable real-time 3D reconstruction
- Successful gesture-based interaction without handheld controllers

Testing has also highlighted areas for continued improvement, including reducing false detections near reflective surfaces and improving robustness for partially occluded objects.

---

## Future Development

Future work will focus on:

- Multi-user shared spatial experiences
- Improved on-device machine learning performance
- Expanded object recognition categories
- Reduced perception latency
- More robust tracking under varying lighting conditions
- Improved handling of object occlusion
- Enhanced inventory search and visualization features

---

## Applications

Potential applications include:

- Laboratory inventory management
- Warehouse asset tracking
- Retail inventory systems
- Smart buildings
- Digital twins
- Facility management
- Indoor navigation
- Assistive spatial technologies

---

## Authors

Developed as part of the Purdue University **VIP Image Processing and Analysis with Applications (VIP-IPA)** program.

---

## License

This project is intended for educational and research purposes.
