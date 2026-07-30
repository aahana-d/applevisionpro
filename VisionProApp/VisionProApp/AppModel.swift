//
//  AppModel.swift
//  VisionProApp
//
//  Created by Donny Weintz on 1/24/26.
//
//  Thuis file defines the AppModel class, which will serve as the control for the app. This will include toggling between views and using ARKit to scan the room and store locations of 3D objects.

import Foundation
import ARKit
import RealityKit

@Observable  // allow class to automatically notify observers when properties change
class AppModel {
    var isImmersiveSpaceOpen = false
    
    // ARKit components
    let session = ARKitSession()  // connection to cameras and sensors
    let sceneInfo = SceneReconstructionProvider()  // use LiDAR to create 3D mesh of enviornment
    
    // array to hold the locations of detected objects
    var detectedObjects: [DetectedObject] = []
    
    // ...
    
    // implement ARKit logic here
    func startARSession() async {
        
    }
    
    // define functions to read and display scene data. Will have to
    // read documentation for how to do this
    
    // according to documentation, out of the box, SceneRecontructionProvider() can classify mesh faces as wall, floor, ceiling, table, seat, window, door, stairs, bed, cabinet, homeAppliance, tv, and plant.
}

// simple struct to hold object data
struct DetectedObject: Identifiable {
    let id: UUID
    let name: String
    let position: SIMD3<Float>
}
