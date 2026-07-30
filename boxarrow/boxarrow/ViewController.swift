//
//  ViewController.swift
//  boxarrow
//
//  Created by Nived Ambadipudi on 2/15/26.
//

import UIKit
import Metal
import MetalKit
import ARKit

extension MTKView : RenderDestinationProvider {
}

class ViewController: UIViewController, MTKViewDelegate, ARSessionDelegate {
    
    var session: ARSession!
    var renderer: Renderer!
    var arrowOverlayView: ArrowOverlayView!
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Set the view's delegate
        session = ARSession()
        session.delegate = self
        
        // Set the view to use the default device
        if let view = self.view as? MTKView {
            view.device = MTLCreateSystemDefaultDevice()
            view.backgroundColor = UIColor.clear
            view.delegate = self
            
            guard view.device != nil else {
                print("Metal is not supported on this device")
                return
            }
            
            // Configure the renderer to draw to the view
            renderer = Renderer(session: session, metalDevice: view.device!, renderDestination: view)
            
            renderer.drawRectResized(size: view.bounds.size)
        }
        
        // Arrow overlay on top of AR view — points toward the anchored box
        arrowOverlayView = ArrowOverlayView(frame: view.bounds)
        arrowOverlayView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        arrowOverlayView.setVisible(false)
        view.addSubview(arrowOverlayView)
        
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(ViewController.handleTap(gestureRecognize:)))
        view.addGestureRecognizer(tapGesture)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        
        // Create a session configuration
        let configuration = ARWorldTrackingConfiguration()

        // Run the view's session
        session.run(configuration)
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        
        // Pause the view's session
        session.pause()
    }
    
    @objc
    func handleTap(gestureRecognize: UITapGestureRecognizer) {
        // Create anchor using the camera's current position
        if let currentFrame = session.currentFrame {
            
            // Create a transform with a translation of 0.2 meters in front of the camera
            var translation = matrix_identity_float4x4
            translation.columns.3.z = -0.2
            let transform = simd_mul(currentFrame.camera.transform, translation)
            
            // Add a new anchor to the session
            let anchor = ARAnchor(transform: transform)
            session.add(anchor: anchor)
        }
    }
    
    // MARK: - MTKViewDelegate
    
    // Called whenever view changes orientation or layout is changed
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        renderer.drawRectResized(size: size)
    }
    
    // Called whenever the view needs to render
    func draw(in view: MTKView) {
        renderer.update()
        updateArrowToTarget()
    }
    
    /// Project the first anchor (the box) to screen space and point the arrow at it.
    private func updateArrowToTarget() {
        guard let frame = session.currentFrame,
              let anchor = frame.anchors.first else {
            arrowOverlayView.setVisible(false)
            return
        }
        arrowOverlayView.setVisible(true)
        
        let viewportSize = view.bounds.size
        let viewMatrix = frame.camera.viewMatrix(for: .landscapeRight)
        let projMatrix = frame.camera.projectionMatrix(for: .landscapeRight, viewportSize: viewportSize, zNear: 0.001, zFar: 1000)
        
        let worldPos = SIMD4<Float>(
            anchor.transform.columns.3.x,
            anchor.transform.columns.3.y,
            anchor.transform.columns.3.z,
            1
        )
        var viewPos = viewMatrix * worldPos
        let clipPos = projMatrix * viewPos
        
        // If target is behind camera, show U-turn signal instead of arrow
        if viewPos.z >= 0 {
            arrowOverlayView.showUTurn()
            return
        }
        
        let w = clipPos.w
        guard w > 0 else {
            arrowOverlayView.setVisible(false)
            return
        }
        
        let ndcX = CGFloat(clipPos.x / w)
        let ndcY = CGFloat(clipPos.y / w)
        let screenX = (ndcX * 0.5 + 0.5) * viewportSize.width
        let screenY = (1.0 - (ndcY * 0.5 + 0.5)) * viewportSize.height
        arrowOverlayView.pointToward(screenPoint: CGPoint(x: screenX, y: screenY))
    }
    
    // MARK: - ARSessionDelegate
    
    func session(_ session: ARSession, didFailWithError error: Error) {
        // Present an error message to the user
        
    }
    
    func sessionWasInterrupted(_ session: ARSession) {
        // Inform the user that the session has been interrupted, for example, by presenting an overlay
        
    }
    
    func sessionInterruptionEnded(_ session: ARSession) {
        // Reset tracking and/or remove existing anchors if consistent tracking is required
        
    }
}
