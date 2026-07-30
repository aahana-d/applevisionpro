//
//  ContentView.swift
//  SimulatorYolo
//
//  Created by Nived Ambadipudi on 2/8/26.
//

import SwiftUI
import CoreVideo

struct ContentView: View {

    @State private var reader: VideoFrameReader?
    @State private var pixelBuffer: CVPixelBuffer?
    @State private var detections: [DetectionBox] = []
    @State private var running = false
    @State private var loopTask: Task<Void, Never>? = nil

    private let runner = YOLOModelRunner()

    var body: some View {

        VStack(spacing: 20) {

            ZStack {
                PixelBufferPreview(pixelBuffer: pixelBuffer)

                GeometryReader { geo in
                    ForEach(detections) { det in
                        let r = convert(det.rect, in: geo.size)

                        Rectangle()
                            .stroke(lineWidth: 2)
                            .frame(width: r.width, height: r.height)
                            .position(x: r.midX, y: r.midY)
                            .overlay(alignment: .topLeading) {
                                Text("\(det.label) \(Int(det.confidence * 100))%")
                                    .font(.caption2)
                                    .padding(4)
                                    .background(.black.opacity(0.6))
                                    .foregroundStyle(.white)
                                    .offset(x: r.minX, y: r.minY - 18)
                            }
                    }
                }
            }

            HStack {
                Button(running ? "Stop" : "Start") {
                    toggleRun()
                }

                Button("Step") {
                    stepOnce()
                }
            }
        }
        .padding()
        .task {
            reader = await VideoFrameReader.make(bundleVideoName: "sample", ext: "mp4")
        }
        .onDisappear {
            loopTask?.cancel()
            loopTask = nil
        }
    }

    private func toggleRun() {
        running.toggle()

        if running {
            loopTask?.cancel()
            loopTask = Task { @MainActor in
                while running && !Task.isCancelled {
                    stepOnce()
                    try? await Task.sleep(nanoseconds: 33_000_000) // ~30 fps
                }
            }
        } else {
            loopTask?.cancel()
            loopTask = nil
        }
    }

    @MainActor
    private func stepOnce() {
        guard let reader, let runner else { return }
        guard let pb = reader.nextPixelBuffer() else {
            running = false
            loopTask?.cancel()
            loopTask = nil
            return
        }

        pixelBuffer = pb
        detections = runner.detect(pixelBuffer: pb)
    }

    // Vision boundingBox is normalized, origin bottom-left.
    // SwiftUI Geometry is origin top-left.
    private func convert(_ rect: CGRect, in size: CGSize) -> CGRect {
        let w = rect.width * size.width
        let h = rect.height * size.height
        let x = rect.minX * size.width
        let y = (1 - rect.minY - rect.height) * size.height
        return CGRect(x: x, y: y, width: w, height: h)
    }
}
