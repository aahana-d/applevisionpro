//
//  ViewController.swift
//  ObjectDetection-CoreML
//
//  Created by Nived Ambadipudi on 2/9/26.
//

import UIKit
import AVFoundation

class ViewController: UIViewController, AVCaptureVideoDataOutputSampleBufferDelegate {

    private let captureSession = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let sessionQueue = DispatchQueue(label: "camera-session-queue")
    private let statusLabel = UILabel()

    // Limited vocabulary - only water bottles
    // COCO label for water bottles is typically "bottle"
    private let allowedObjectClasses: Set<String> = [
        "bottle"
    ]
    
    private lazy var detector: YOLODetector = {
        YOLODetector(modelName: "yolov8s-world", allowedClasses: allowedObjectClasses)
    }()
    private let overlayView = DetectionOverlayView()
    
    private var frameCount = 0
    private let inferenceEveryNFrames = 5
    private let inferenceQueue = DispatchQueue(label: "yolo-inference")

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupStatusLabel()
        setupOverlay()
        checkCameraAuthorization()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        overlayView.frame = view.bounds
        layoutStatusLabel()
    }

    private func setupOverlay() {
        overlayView.frame = view.bounds
        overlayView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(overlayView)
    }

    // MARK: - UI

    private func setupStatusLabel() {
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.textColor = .white
        statusLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        statusLabel.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        statusLabel.layer.cornerRadius = 10
        statusLabel.layer.masksToBounds = true
        statusLabel.isHidden = true
        view.addSubview(statusLabel)
    }

    private func layoutStatusLabel() {
        let margin: CGFloat = 16
        let height: CGFloat = 80
        let width = view.bounds.width - (margin * 2)
        let y = view.safeAreaInsets.top + margin
        statusLabel.frame = CGRect(x: margin, y: y, width: width, height: height)
    }

    private func setStatus(_ text: String) {
        DispatchQueue.main.async {
            self.statusLabel.text = text
            self.statusLabel.isHidden = false
        }
    }

    private func hideStatus() {
        DispatchQueue.main.async {
            self.statusLabel.isHidden = true
        }
    }

    // MARK: - Camera Permission

    private func checkCameraAuthorization() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupCaptureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self = self else { return }
                if granted {
                    DispatchQueue.main.async {
                        self.setupCaptureSession()
                    }
                } else {
                    self.setStatus("Camera access denied.\nEnable it in Settings → Privacy & Security → Camera.")
                }
            }
        case .denied, .restricted:
            setStatus("Camera access denied/restricted.\nEnable it in Settings → Privacy & Security → Camera.")
        @unknown default:
            break
        }
    }

    // MARK: - Capture Session

    private func setupCaptureSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }

            self.captureSession.beginConfiguration()
            self.captureSession.sessionPreset = .high

            // Clear any previous config
            for input in self.captureSession.inputs {
                self.captureSession.removeInput(input)
            }
            for output in self.captureSession.outputs {
                self.captureSession.removeOutput(output)
            }

            // Pick the best available camera
            let backDiscovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: [
                    .builtInTripleCamera,
                    .builtInDualCamera,
                    .builtInDualWideCamera,
                    .builtInWideAngleCamera,
                    .builtInUltraWideCamera
                ],
                mediaType: .video,
                position: .back
            )

            let frontDiscovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: [
                    .builtInTrueDepthCamera,
                    .builtInWideAngleCamera
                ],
                mediaType: .video,
                position: .front
            )

            guard let device = backDiscovery.devices.first ?? frontDiscovery.devices.first else {
                self.captureSession.commitConfiguration()
                self.setStatus("No camera device available.\nIf you're on Simulator, try running on a real iPhone.")
                return
            }

            do {
                let input = try AVCaptureDeviceInput(device: device)
                if self.captureSession.canAddInput(input) {
                    self.captureSession.addInput(input)
                } else {
                    self.captureSession.commitConfiguration()
                    self.setStatus("Failed to add camera input.")
                    return
                }
            } catch {
                self.captureSession.commitConfiguration()
                self.setStatus("Error creating camera input:\n\(error.localizedDescription)")
                return
            }

            let videoOutput = AVCaptureVideoDataOutput()
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "camera-frame-queue"))

            if self.captureSession.canAddOutput(videoOutput) {
                self.captureSession.addOutput(videoOutput)
            } else {
                self.captureSession.commitConfiguration()
                self.setStatus("Failed to add video output.")
                return
            }

            if let connection = videoOutput.connection(with: .video) {
                if connection.isVideoOrientationSupported {
                    connection.videoOrientation = .portrait
                }
                if connection.isVideoMirroringSupported, device.position == .front {
                    connection.isVideoMirrored = true
                }
            }

            self.captureSession.commitConfiguration()

            DispatchQueue.main.async {
                if self.previewLayer == nil {
                    let previewLayer = AVCaptureVideoPreviewLayer(session: self.captureSession)
                    previewLayer.videoGravity = .resizeAspectFill
                    previewLayer.frame = self.view.bounds
                    self.view.layer.insertSublayer(previewLayer, at: 0)
                    self.previewLayer = previewLayer
                }
            }

            if !self.captureSession.isRunning {
                self.captureSession.startRunning()
            }
            self.hideStatus()

            if !self.detector.isModelLoaded {
                self.setStatus("Add a YOLO Core ML model to the project.\nSee YOLO_SETUP.md for export steps.")
            }
        }
    }

    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard detector.isModelLoaded else { return }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        frameCount += 1
        guard frameCount % inferenceEveryNFrames == 0 else { return }

        inferenceQueue.async { [weak self] in
            guard let self = self else { return }
            self.detector.detect(pixelBuffer: pixelBuffer) { [weak self] detections in
                DispatchQueue.main.async {
                    self?.overlayView.detections = detections
                }
            }
        }
    }
}
