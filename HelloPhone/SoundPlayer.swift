import AVFoundation
import Foundation

@MainActor
final class SoundPlayer {
    static let shared = SoundPlayer()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let sampleRate: Double = 44_100
    private var isConfigured = false

    private init() {}

    func playChime() throws {
        try configureSessionIfNeeded()
        try configureEngineIfNeeded()

        let buffer = try makeChimeBuffer()
        if player.isPlaying {
            player.stop()
        }
        player.scheduleBuffer(buffer, completionHandler: nil)
        if !engine.isRunning {
            try engine.start()
        }
        player.play()
    }

    private func configureSessionIfNeeded() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setActive(true)
        #endif
    }

    private func configureEngineIfNeeded() throws {
        guard !isConfigured else { return }

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw SoundPlayerError.invalidFormat
        }

        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        isConfigured = true
    }

    private func makeChimeBuffer() throws -> AVAudioPCMBuffer {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw SoundPlayerError.invalidFormat
        }

        let duration = 0.55
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw SoundPlayerError.bufferAllocationFailed
        }
        buffer.frameLength = frameCount

        guard let samples = buffer.floatChannelData?[0] else {
            throw SoundPlayerError.bufferAllocationFailed
        }

        // A short two-note chime: C5 followed by E5, each with a quick attack and decay.
        let notes: [(frequency: Double, start: Double, length: Double)] = [
            (523.25, 0.00, 0.32),
            (659.25, 0.16, 0.39)
        ]

        for frame in 0..<Int(frameCount) {
            let time = Double(frame) / sampleRate
            var sample = 0.0
            for note in notes {
                let local = time - note.start
                guard local >= 0, local <= note.length else { continue }
                let attack = min(local / 0.012, 1.0)
                let decay = exp(-3.4 * local / note.length)
                sample += sin(2.0 * .pi * note.frequency * local) * attack * decay
            }
            samples[frame] = Float(max(-1.0, min(1.0, sample * 0.28)))
        }

        return buffer
    }
}

enum SoundPlayerError: LocalizedError {
    case invalidFormat
    case bufferAllocationFailed

    var errorDescription: String? {
        switch self {
        case .invalidFormat:
            return "The audio format could not be created."
        case .bufferAllocationFailed:
            return "The chime audio buffer could not be created."
        }
    }
}
