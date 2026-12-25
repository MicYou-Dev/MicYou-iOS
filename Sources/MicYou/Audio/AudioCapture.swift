// SPDX-License-Identifier: GPL-3.0-or-later

@preconcurrency import AVFoundation
import Foundation
import MicYouCore
import MicYouShared
import os

struct CaptureConfig: Equatable, Sendable {
    var sampleRate: Double
    var channels: AVAudioChannelCount
    var voiceProcessing: Bool
    /// Full bandwidth recording from AirPods that support it on iOS 26, the system ignores it for other routes
    var highQualityBluetooth: Bool
    var input: InputPreference
    /// How the device is held, so stereo from the built-in microphones keeps left on the left
    var stereoOrientation: AVAudioSession.StereoOrientation
}

enum CaptureError: LocalizedError {
    case permissionDenied
    case noInput
    case converterUnavailable

    var errorDescription: String? {
        switch self {
        case .permissionDenied: L10n.Failure.micDenied
        case .noInput: L10n.Failure.noMicrophone
        case .converterUnavailable: L10n.Failure.formatUnsupported
        }
    }
}

/// Captures the microphone and delivers interleaved little-endian Int16 PCM in the requested format
/// Thread safety: session and engine work runs on a private serial queue, the tap on an AVAudioEngine thread,
/// and the two share conversion state, gain and handler through an unfair lock
final class AudioCapture: @unchecked Sendable {
    /// PCM bytes, the RMS level in dBFS (mono or stereo) and whether the limiter had to catch a peak
    typealias Handler = @Sendable (_ pcm: Data, _ level: AudioLevel, _ limited: Bool) -> Void

    enum Event: Sendable {
        /// A call or another app took the microphone, no audio arrives until it is resumed
        case interrupted
        case resumed
        /// The engine could not be restarted, `resume()` tries again
        case resumeFailed
        /// The system input mute changed, for example with a press on the AirPods stem
        case systemMute(Bool)
    }

    typealias EventHandler = @Sendable (Event) -> Void

    struct TapState: @unchecked Sendable {
        var converter: AVAudioConverter?
        var outputFormat: AVAudioFormat?
        var targetSampleRate: Double = 48000
        var targetChannels: AVAudioChannelCount = 1
        var upmix = false
        var gain: Float = 1
        var handler: Handler?
    }

    let log = Logger.micyou("capture")
    /// Activating the session and starting the engine block for a round trip to the audio server,
    /// often longer than an animation frame, so none of it runs on the main thread
    let queue = DispatchQueue(label: "com.chouchiu.micyou.capture", qos: .userInitiated)
    let notificationQueue = OperationQueue()
    let tapState = OSAllocatedUnfairLock(initialState: TapState())
    // Only touched on the tap thread
    var processor = SampleProcessor()
    /// Reused while the format and block size stay the same
    var converted: AVAudioPCMBuffer?
    // Only touched on queue
    var engine: AVAudioEngine?
    var tapInstalled = false
    var engineObserver: NSObjectProtocol?
    var config: CaptureConfig?
    var onEvent: EventHandler?
    var observers: [NSObjectProtocol] = []
    var pendingRestart: DispatchWorkItem?
    /// The pending restart follows an interruption or a request, not an echo of our own restart
    var restartForced = false
    var isRunning = false
    /// Stopped by an interruption or a failed restart, until a restart succeeds
    var isInterrupted = false
    /// The app's mute, mirrored to the system input mute only while recording from a Bluetooth headset
    var appMuted = false

    init() {
        notificationQueue.underlyingQueue = queue
        notificationQueue.maxConcurrentOperationCount = 1
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        if let engineObserver { NotificationCenter.default.removeObserver(engineObserver) }
    }

    static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    /// Resumes once the engine runs, calls are applied in order with stop
    func start(_ config: CaptureConfig, handler: @escaping Handler, onEvent: @escaping EventHandler) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.startOnQueue(config, handler: handler, onEvent: onEvent)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Returns at once, the engine stops on the capture queue after any start that is still running
    func stop() {
        queue.async { self.stopOnQueue() }
    }

    /// Switches the microphone, a running engine restarts on the new one
    func setInput(_ preference: InputPreference) {
        queue.async {
            guard self.isRunning, var config = self.config, config.input != preference else { return }
            config.input = preference
            self.config = config
            // An interrupted engine picks the new input up when it resumes
            if !self.isInterrupted { self.scheduleRestart(force: true) }
        }
    }

    /// Switches Bluetooth high quality recording, a running engine restarts with it
    func setHighQualityBluetooth(_ enabled: Bool) {
        queue.async {
            guard self.isRunning, var config = self.config, config.highQualityBluetooth != enabled else { return }
            config.highQualityBluetooth = enabled
            self.config = config
            if !self.isInterrupted { self.scheduleRestart(force: true) }
        }
    }

    /// Keeps the system input mute equal to the app's while recording from a Bluetooth headset,
    /// so a press on the AirPods stem toggles from the right state
    /// Set before capture starts it is stored and applied once the session is active
    func setSystemMuted(_ muted: Bool) {
        queue.async {
            self.appMuted = muted
            self.syncSystemMute()
        }
    }

    /// Follows the interface orientation, which only changes on iPad
    func setStereoOrientation(_ orientation: AVAudioSession.StereoOrientation) {
        queue.async {
            guard var config = self.config, config.stereoOrientation != orientation else { return }
            config.stereoOrientation = orientation
            self.config = config
            guard self.isRunning, config.channels == 2 else { return }
            do {
                try AVAudioSession.sharedInstance().setPreferredInputOrientation(orientation)
            } catch {
                self.log.notice("Setting the stereo orientation failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Microphones the user can pick from, read on the capture queue since the session may need its category first
    func inputPorts() async -> [InputPort] {
        await withCheckedContinuation { continuation in
            queue.async {
                let session = AVAudioSession.sharedInstance()
                // Only a recording category lists inputs, a running capture has set it already
                if !self.isRunning && session.category != .playAndRecord {
                    try? session.setCategory(.playAndRecord, mode: .default, options: Self.baseCategoryOptions)
                }
                continuation.resume(returning: (session.availableInputs ?? []).map(InputPort.init))
            }
        }
    }

    /// Tries again after an interruption that did not end cleanly, for example once the app is back in the foreground
    func resume() {
        queue.async {
            guard self.isRunning, self.isInterrupted else { return }
            self.scheduleRestart(force: true)
        }
    }

    /// Software input gain in dB, applied before the limiter, safe to change while running
    func setGain(dB: Double) {
        let linear = SampleProcessor.linearGain(dB: dB)
        tapState.withLock { $0.gain = linear }
    }

    // MARK: Lifecycle, always on queue

    private func startOnQueue(_ config: CaptureConfig, handler: @escaping Handler, onEvent: @escaping EventHandler) throws {
        stopOnQueue()
        guard AVAudioApplication.shared.recordPermission == .granted else { throw CaptureError.permissionDenied }
        self.config = config
        self.onEvent = onEvent
        tapState.withLock {
            $0.handler = handler
            $0.targetSampleRate = config.sampleRate
            $0.targetChannels = config.channels
        }
        try configureSession(config)
        try startEngine(config)
        observeSession()
        isRunning = true
        // The route is known now that the session is active
        syncSystemMute()
    }

    private func stopOnQueue() {
        if isRunning { log.info("Capture stopped") }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        pendingRestart?.cancel()
        pendingRestart = nil
        tearDownEngine()
        tapState.withLock {
            $0.handler = nil
            $0.converter = nil
            $0.outputFormat = nil
        }
        // Also after a start that failed halfway, the session may already be active
        if config != nil {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            // The mute is stored for the next session otherwise
            if AVAudioApplication.shared.isInputMuted { try? AVAudioApplication.shared.setInputMuted(false) }
        }
        isRunning = false
        isInterrupted = false
        restartForced = false
        config = nil
        onEvent = nil
    }
}
