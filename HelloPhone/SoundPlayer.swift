import AVFoundation
import Foundation

/// Owns audio engine and session work off the main actor so playback stays
/// responsive and does not trigger iOS main-thread hang-risk warnings.
actor SoundPlayer {
    static let shared = SoundPlayer()

    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private let sampleRate: Double = 44_100
    private var isEngineConfigured = false
    private var isSessionConfigured = false
    private var latestRequestID = 0
    private var activeRequestID: Int?
    private var audioEpoch = 0
    private var teardownTask: Task<Void, Never>?
    private var sessionLocked = false
    private var sessionWaiters: [CheckedContinuation<Void, Never>] = []

    private init() {
        #if os(iOS)
        // Actor initializers are nonisolated, so register the reset observer
        // here instead of calling an actor-isolated helper.
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: nil
        ) { _ in
            Task {
                await SoundPlayer.shared.handleMediaServicesReset()
            }
        }
        #endif
    }

    func playChime(requestID: Int) async throws {
        // Ignore submissions that lost the tap-time race to a newer request.
        guard requestID > latestRequestID else { return }
        latestRequestID = requestID

        while true {
            let epoch = audioEpoch

            // Finish any in-flight idle teardown before starting again so a late
            // deactivation cannot undo a newly requested chime.
            if let teardownTask {
                await teardownTask.value
            }
            guard requestID == latestRequestID else { return }
            guard epoch == audioEpoch else { continue }

            do {
                try await prepareSessionIfNeeded(requestID: requestID, epoch: epoch)
                guard requestID == latestRequestID else { return }
                guard epoch == audioEpoch else { continue }

                try configureEngineIfNeeded()
                let buffer = try makeChimeBuffer()
                guard requestID == latestRequestID else { return }
                guard epoch == audioEpoch else { continue }

                player.stop()
                activeRequestID = requestID
                player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in
                    Task {
                        await self.playbackDidFinish(requestID: requestID)
                    }
                }

                if !engine.isRunning {
                    engine.prepare()
                    try engine.start()
                }
                try player.playAudio()
                return
            } catch {
                if requestID == latestRequestID, epoch != audioEpoch {
                    continue
                }
                await cleanupFailedPlayback(requestID: requestID, epoch: epoch)
                throw error
            }
        }
    }

    private func isCurrent(requestID: Int, epoch: Int) -> Bool {
        requestID == latestRequestID && epoch == audioEpoch
    }

    private func prepareSessionIfNeeded(requestID: Int, epoch: Int) async throws {
        #if os(iOS)
        await lockSession()
        defer { unlockSession() }

        // A newer tap or media-services reset may have arrived while waiting
        // for the session lock. Skip the unnecessary activation in that case.
        guard isCurrent(requestID: requestID, epoch: epoch) else { return }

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

    private func playbackDidFinish(requestID: Int) {
        // Stopping the player also delivers this callback. Ignore completions
        // from a superseded chime so they cannot halt a newer playback.
        guard requestID == latestRequestID, activeRequestID == requestID else { return }
        beginTeardown(requestID: requestID)
    }

    private func cleanupFailedPlayback(requestID: Int, epoch: Int) async {
        guard isCurrent(requestID: requestID, epoch: epoch) else { return }

        // Flush any buffer queued before a failed start, then stop the engine
        // before suspending so a later tap cannot inherit leftover playback.
        activeRequestID = nil
        player.stop()
        if engine.isRunning {
            engine.stop()
        }

        beginTeardown(requestID: requestID)
        if let teardownTask {
            await teardownTask.value
        }
    }

    private func beginTeardown(requestID: Int) {
        activeRequestID = nil
        teardownTask = Task {
            await self.tearDownPlaybackIfIdle(requestID: requestID)
        }
    }

    private func tearDownPlaybackIfIdle(requestID: Int) async {
        guard requestID == latestRequestID else { return }

        player.stop()
        if engine.isRunning {
            engine.stop()
        }

        // A newer tap may have arrived while the engine was stopping. Leave
        // the session active so that request can restart playback immediately.
        guard requestID == latestRequestID else { return }

        await deactivateSessionIfNeeded()
    }

    private func deactivateSessionIfNeeded() async {
        #if os(iOS)
        await lockSession()
        defer { unlockSession() }

        // Async deactivation stays off the main thread and notifies other
        // audio clients that they may resume.
        _ = try? await AVAudioSession.sharedInstance().deactivate(
            options: [.notifyOthersOnDeactivation]
        )
        #endif
    }

    private func lockSession() async {
        if !sessionLocked {
            sessionLocked = true
            return
        }

        await withCheckedContinuation { continuation in
            sessionWaiters.append(continuation)
        }
    }

    private func unlockSession() {
        if sessionWaiters.isEmpty {
            sessionLocked = false
        } else {
            sessionWaiters.removeFirst().resume()
        }
    }

    #if os(iOS)
    private func handleMediaServicesReset() {
        // iOS invalidates the session and audio graph; the next tap must
        // restore category/options and rebuild the engine from scratch.
        audioEpoch += 1
        activeRequestID = nil
        isSessionConfigured = false
        isEngineConfigured = false

        player.stop()
        engine.stop()
        engine = AVAudioEngine()
        player = AVAudioPlayerNode()
    }
    #endif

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
