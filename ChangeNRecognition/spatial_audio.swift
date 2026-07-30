import AVFoundation
import RealityKit
import SwiftUI

@MainActor
@Observable
class SpatialAudioManager {
    
    // Audio engine for spatial audio
    private var audioEngine: AVAudioEngine?
    private var audioPlayerNode: AVAudioPlayerNode?
    private var audioEnvironment: AVAudioEnvironmentNode?
    
    // Audio sources for different severity levels
    private var pingBuffer: AVAudioPCMBuffer?
    private var alertBuffer: AVAudioPCMBuffer?
    private var criticalBuffer: AVAudioPCMBuffer?
    
    // isEnabled = turn audio on/off, masterVolume = how loud (0.0 to 1.0)
    var isEnabled = true
    var masterVolume: Float = 0.5
    
    init() {
        // When this manager is created, set up the audio engine and load sounds
        setupAudioEngine()
        loadAudioSamples()
    }
    
    
    private func setupAudioEngine() {
        // Create the three main components of our audio system
        audioEngine = AVAudioEngine()
        audioPlayerNode = AVAudioPlayerNode()
        audioEnvironment = AVAudioEnvironmentNode()
        
        // Make sure all components were created successfully before continuing
        guard let engine = audioEngine,
              let player = audioPlayerNode,
              let environment = audioEnvironment else {
            print("Failed to create audio components")
            return
        }
        
        // Attach the player and environment to the engine
        engine.attach(player)
        engine.attach(environment)
        
        // Format specifies the audio quality and channels (stereo/mono)
        engine.connect(player, to: environment, format: player.outputFormat(forBus: 0))
        engine.connect(environment, to: engine.mainMixerNode, format: environment.outputFormat(forBus: 0))
        
        // Configure spatial audio environment
        // HRTF = Head-Related Transfer Function - makes audio sound realistic in 3D
        environment.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
        environment.renderingAlgorithm = .HRTF // Head-related transfer function
        

        do {
            try engine.start()
            print("Spatial audio engine started")
        } catch {
            print("Failed to start audio engine: \(error)")
        }
    }
    
    private func loadAudioSamples() {
        // Create three different alert sounds 
        pingBuffer = generatePingSound(frequency: 800, duration: 0.3)
        alertBuffer = generatePingSound(frequency: 600, duration: 0.5)
        criticalBuffer = generateCriticalAlertSound()
        print("Audio samples loaded")
    }
    
    
    private func generatePingSound(frequency: Float, duration: Float) -> AVAudioPCMBuffer? {

        guard let engine = audioEngine else { return nil }
        
        // Calculate how many total samples we need for this duration
        let sampleRate = engine.mainMixerNode.outputFormat(forBus: 0).sampleRate
        let frameCount = AVAudioFrameCount(sampleRate * Double(duration))
        
        // Create a buffer to hold the audio data
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: engine.mainMixerNode.outputFormat(forBus: 0),
            frameCapacity: frameCount
        ) else { return nil }
        
        buffer.frameLength = frameCount
        guard let floatData = buffer.floatChannelData else { return nil }
        
        let channelCount = Int(buffer.format.channelCount)
        
        for frame in 0..<Int(frameCount) {
            let time = Float(frame) / Float(sampleRate)
            // Create a fading amplitude using exponential decay (starts loud, gets quiet)
            let amplitude = Float(0.3) * exp(-5.0 * time)
            let sample = amplitude * sin(2.0 * .pi * frequency * time)
            
            // Copy this sample to all audio channels
            for channel in 0..<channelCount {
                floatData[channel][frame] = sample
            }
        }
        
        return buffer
    }
    
    private func generateCriticalAlertSound() -> AVAudioPCMBuffer? {
        // Generate a more urgent two-tone alert sound for critical issues
        guard let engine = audioEngine else { return nil }
        
        let sampleRate = engine.mainMixerNode.outputFormat(forBus: 0).sampleRate
        let frameCount = AVAudioFrameCount(sampleRate * 1.0) // 1 second
        
        // Create buffer to hold the audio
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: engine.mainMixerNode.outputFormat(forBus: 0),
            frameCapacity: frameCount
        ) else { return nil }
        
        buffer.frameLength = frameCount
        guard let floatData = buffer.floatChannelData else { return nil }
        
        let channelCount = Int(buffer.format.channelCount)
        
        // Generate alternating two-tone alert
        for frame in 0..<Int(frameCount) {
            let time = Float(frame) / Float(sampleRate)
            let frequency: Float = (Int(time * 4) % 2 == 0) ? 1000 : 800
            // Fade out more slowly than regular ping (sounds more urgent)
            let amplitude = Float(0.4) * exp(-2.0 * time)
            let sample = amplitude * sin(2.0 * .pi * frequency * time)
            
            for channel in 0..<channelCount {
                floatData[channel][frame] = sample
            }
        }
        
        return buffer
    }
    
    
    func playPingAtLocation(position: SIMD3<Float>, severity: DisplacementSeverity, objectId: UUID) {
        // Play a 3D audio ping at a specific location in space
        guard isEnabled else { return }
        
        let buffer: AVAudioPCMBuffer?
        switch severity {
        case .minor:
            buffer = pingBuffer
        case .moderate:
            buffer = alertBuffer
        case .major, .critical:
            buffer = criticalBuffer
        }
        
        // Make sure we have a valid sound and audio components
        guard let audioBuffer = buffer,
              let player = audioPlayerNode,
              let environment = audioEnvironment else { return }
        
        environment.reverbBlend = 0.2
        
        player.stop()
        player.scheduleBuffer(audioBuffer, at: nil, options: []) {
            print("Ping completed at \(position)")
        }
        
        if !player.isPlaying {
            player.play()
        }
        
        print("Playing \(severity.rawValue) alert at position \(position)")
    }
    
    func playMultiplePings(for displacedObjects: [DisplacedObject]) {
        // Play a sequence of pings for multiple displaced objects
        guard isEnabled else { return }
        
        // Loop through each displaced object
        for (index, displaced) in displacedObjects.enumerated() {
            let delay = TimeInterval(index) * 0.5
            
            Task {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                
                // If object is missing (no current position), use its last known position
                let position = displaced.currentPosition ?? displaced.originalObject.position
                
                playPingAtLocation(
                    position: position,
                    severity: displaced.severity,
                    objectId: displaced.originalObject.id
                )
            }
        }
    }
    
    func updateListenerPosition(_ position: SIMD3<Float>) {
        // Update where the user is in 3D space
        audioEnvironment?.listenerPosition = AVAudio3DPoint(x: position.x, y: position.y, z: position.z)
    }
    
    func stop() {
        // Stop playback and turn off the engine
        audioPlayerNode?.stop()
        audioEngine?.stop()
        print("Spatial audio stopped")
    }
}
