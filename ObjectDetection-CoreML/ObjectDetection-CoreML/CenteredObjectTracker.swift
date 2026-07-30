//
//  CenteredObjectTracker.swift
//  ObjectDetection-CoreML
//
//  Tracks objects that are centered in the camera view and creates meshes
//  after they've been centered for 2 seconds.
//

import Foundation
import simd
import UIKit
import CoreGraphics

/// Tracks an object's centered state
private struct CenteredObject {
    let detection: Detection
    let firstSeenAt: Date
    let position3D: simd_float3
    let size3D: simd_float3
}

/// Manages tracking of centered objects
final class CenteredObjectTracker {
    
    private var centeredObjects: [String: CenteredObject] = [:]
    private let centerThreshold: CGFloat = 0.15 // How close to center (normalized 0-1)
    private let requiredDuration: TimeInterval = 2.0 // 2 seconds
    
    /// Check if detection is centered and return objects ready for mesh creation
    func processDetections(_ detections: [(position: simd_float3, size: simd_float3, detection: Detection)]) -> [(position: simd_float3, size: simd_float3, detection: Detection)] {
        let now = Date()
        var readyForMesh: [(position: simd_float3, size: simd_float3, detection: Detection)] = []
        
        // Screen center in normalized coordinates
        let screenCenter = CGPoint(x: 0.5, y: 0.5)
        
        // Check each detection
        for (position, size, detection) in detections {
            let detectionCenter = CGPoint(
                x: detection.rect.midX,
                y: detection.rect.midY
            )
            
            // Calculate distance from screen center
            let distance = sqrt(
                pow(detectionCenter.x - screenCenter.x, 2) +
                pow(detectionCenter.y - screenCenter.y, 2)
            )
            
            let objectId = "\(detection.label)_\(Int(position.x * 100))_\(Int(position.y * 100))_\(Int(position.z * 100))"
            
            if distance <= centerThreshold {
                // Object is centered
                if let existing = centeredObjects[objectId] {
                    // Update position/size but keep original timestamp
                    centeredObjects[objectId] = CenteredObject(
                        detection: detection,
                        firstSeenAt: existing.firstSeenAt,
                        position3D: position,
                        size3D: size
                    )
                    
                    // Check if it's been centered long enough
                    let elapsed = now.timeIntervalSince(existing.firstSeenAt)
                    if elapsed >= requiredDuration {
                        readyForMesh.append((position, size, detection))
                    }
                } else {
                    // First time seeing this object centered
                    centeredObjects[objectId] = CenteredObject(
                        detection: detection,
                        firstSeenAt: now,
                        position3D: position,
                        size3D: size
                    )
                }
            } else {
                // Object is not centered - remove from tracking
                centeredObjects.removeValue(forKey: objectId)
            }
        }
        
        // Remove objects that are no longer detected
        let currentIds = Set(detections.map { "\($0.detection.label)_\(Int($0.position.x * 100))_\(Int($0.position.y * 100))_\(Int($0.position.z * 100))" })
        centeredObjects = centeredObjects.filter { currentIds.contains($0.key) }
        
        return readyForMesh
    }
    
    /// Clear all tracking
    func reset() {
        centeredObjects.removeAll()
    }
}
