import AVFoundation
import Foundation

/// Owns audio engine and session work off the main actor so playback stays
/// responsive and does not trigger iOS main-thread hang-risk warnings.
actor SoundPlayer {
    static let shared = SoundPlayer()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let sampleRate: Double = 44_100
    private var isEngineConfigured = false
    private var isSessionConfigured = false
    private var playGeneration = 0
    private var activeGeneration: Int?
    private var teardownTask: Task<Void, Never>?

    private init() {}

    func playChime() async throws {
        playGeneration += 1
        let generation = playGeneration

        // Finish any in-flight idle teardown before starting again so a late
        // deactivation cannot undo a newly requested chime.
        if let teardownTask {
            await teardownTask.value
        }
        guard generation == playGeneration else { return }

        try await prepareSessionIfNeeded()
        guard generation == playGeneration else { return }

        try configureEngineIfNeeded()
        let buffer = try makeChimeBuffer()
        guard generation == playGeneration else { return }

        if player.isPlaying {
            player.stop()
        }

        activeGeneration = generation
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in
            Task {
                await self.playbackDidFinish(generation: generation)
            }
        }

        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
        player.play()
    }

    private func prepareSessionIfNeeded() async throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()

        // setCategory is a synchronous XPC call. Keep it off the main thread,
        // and do not re-apply it after the session is already active.
        if !isSessionConfigured {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            isSessionConfigured = true
        }

        // iOS 27's async activate API avoids blocking the caller. Re-activate
        // on each play so interruptions can recover without setActive.
        let activated = try await session.activate()
        guard activated else {
            throw SoundPlayerError.sessionActivationFailed
        }
        #endif
    }

    private func configureEngineIfNeeded() throws {
        guard !isEngineConfigured else { return }

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw SoundPlayerError.invalidFormat
        }

        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        isEngineConfigured = true
    }

    private func playbackDidFinish(generation: Int) {
        // Stopping the player also delivers this callback. Ignore completions
        // from a superseded chime so they cannot halt a newer playback.
        guard generation == playGeneration, activeGeneration == generation else { return }
        activeGeneration = nil

        teardownTask = Task {
            await self.tearDownPlaybackIfIdle(generation: generation)
        }
    }

    private func tearDownPlaybackIfIdle(generation: Int) async {
        guard generation == playGeneration else { return }

        player.stop()
        if engine.isRunning {
            engine.stop()
        }

        // A newer tap may have arrived while the engine was stopping. Leave
        // the session active so that request can restart playback immediately.
        guard generation == playGeneration else { return }

        #if os(iOS)
        // Async deactivation stays off the main thread and notifies other
        // audio clients that they may resume.
        _ = try? await AVAudioSession.sharedInstance().deactivate(
            options: [.notifyOthersOnDeactivation]
        )
        #endif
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

nonisolated enum SoundPlayerError: LocalizedError, Sendable {
    case invalidFormat
    case bufferAllocationFailed
    case sessionActivationFailed

    var errorDescription: String? {
        switch self {
        case .invalidFormat:
            return "The audio format could not be created."
        case .bufferAllocationFailed:
            return "The chime audio buffer could not be created."
        case .sessionActivationFailed:
            return "The audio session could not be activated."
        }
    }
}
