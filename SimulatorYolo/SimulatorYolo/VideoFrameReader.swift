//
//  VideoFrame.swift
//  SimulatorYolo
//
//  Created by Nived Ambadipudi on 2/8/26.
//

import AVFoundation
import CoreVideo

final class VideoFrameReader {
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput

    private init(reader: AVAssetReader, output: AVAssetReaderTrackOutput) {
        self.reader = reader
        self.output = output
    }

    static func make(bundleVideoName: String, ext: String) async -> VideoFrameReader? {
        guard let url = Bundle.main.url(forResource: bundleVideoName, withExtension: ext) else {
            print("Video not found in bundle: \(bundleVideoName).\(ext)")
            return nil
        }

        let asset = AVAsset(url: url)

        // ✅ visionOS-safe: async track loading
        let videoTracks: [AVAssetTrack]
        do {
            videoTracks = try await asset.loadTracks(withMediaType: .video)
        } catch {
            print("Failed to load video tracks: \(error)")
            return nil
        }

        guard let track = videoTracks.first else {
            print("No video tracks found.")
            return nil
        }

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            print("AVAssetReader init error: \(error)")
            return nil
        }

        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
            ]
        )
        output.alwaysCopiesSampleData = false

        guard reader.canAdd(output) else {
            print("Reader cannot add output.")
            return nil
        }
        reader.add(output)

        guard reader.startReading() else {
            print("Reader failed to start: \(String(describing: reader.error))")
            return nil
        }

        return VideoFrameReader(reader: reader, output: output)
    }

    func nextPixelBuffer() -> CVPixelBuffer? {
        guard let sampleBuffer = output.copyNextSampleBuffer(),
              let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return nil
        }
        return pb
    }
}
