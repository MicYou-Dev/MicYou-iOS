// SPDX-License-Identifier: GPL-3.0-or-later

@preconcurrency import AVFoundation
import Foundation
import MicYouCore
import os

extension AudioCapture {
    static let baseCategoryOptions: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers]

    /// High quality Bluetooth only works in the default mode, voice processing keeps the call quality link
    /// With HFP allowed as well, routes that cannot record in high quality fall back to it
    static func categoryOptions(_ config: CaptureConfig) -> AVAudioSession.CategoryOptions {
        var options = baseCategoryOptions
        if #available(iOS 26, *), config.highQualityBluetooth, !config.voiceProcessing {
            options.insert(.bluetoothHighQualityRecording)
        }
        return options
    }

    /// Configures category, preferred input/polar pattern before activating the session so the
    /// audio server settles on the target route in one step rather than bouncing formats mid-start
    func configureSession(_ config: CaptureConfig) throws {
        let session = AVAudioSession.sharedInstance()
        // voiceChat enables echo cancellation, noise suppression and AGC
        // measurement would bypass the system input gain and sounds far too quiet
        let mode: AVAudioSession.Mode = config.voiceProcessing ? .voiceChat : .default
        try session.setCategory(.playAndRecord, mode: mode, options: Self.categoryOptions(config))
        try? session.setPreferredSampleRate(config.sampleRate)
        try? session.setPreferredIOBufferDuration(0.01)
        let configuredStereo = applyInput(config, session: session)
        try session.setActive(true)
        if configuredStereo {
            applyStereoChannelSettings(config, session: session)
        }
    }

    /// Routes the chosen microphone, falling back to the system choice when it is not connected
    /// Returns true when a stereo polar pattern was configured on the built-in microphone
    private func applyInput(_ config: CaptureConfig, session: AVAudioSession) -> Bool {
        let inputs = session.availableInputs ?? []
        let builtIn = inputs.first { $0.portType == .builtInMic }
        do {
            switch config.input {
            case .external(let uid):
                try session.setPreferredInput(inputs.first { $0.uid == uid })
                return false
            case .builtIn(let position):
                guard let builtIn else {
                    try session.setPreferredInput(nil)
                    return false
                }
                return try preferBuiltIn(builtIn, position: position, config: config, session: session)
            case .automatic:
                // Stereo needs the built-in microphones, headsets record mono
                if config.channels == 2, let builtIn {
                    return try preferBuiltIn(builtIn, position: nil, config: config, session: session)
                } else {
                    try session.setPreferredInput(nil)
                    return false
                }
            }
        } catch {
            log.notice("Selecting the input failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// The built-in mic records stereo only when a data source with a stereo polar pattern is selected
    private func preferBuiltIn(
        _ port: AVAudioSessionPortDescription,
        position: MicrophonePosition?,
        config: CaptureConfig,
        session: AVAudioSession
    ) throws -> Bool {
        try session.setPreferredInput(port)
        let sources = port.dataSources ?? []
        let chosen = position.flatMap { position in sources.first { $0.orientation == position.orientation } }
        guard config.channels == 2 else {
            if let chosen { try port.setPreferredDataSource(chosen) }
            return false
        }
        // The chosen position keeps priority, stereo only when it can record it, otherwise any data source that can
        let candidates = chosen.map { [$0] } ?? sources
        guard let source = candidates.first(where: { $0.supportedPolarPatterns?.contains(.stereo) == true }) else {
            if let chosen { try port.setPreferredDataSource(chosen) }
            // What the hardware offers in this mode, voice processing for one may leave out the stereo pattern
            let offered = sources.map { source in
                "\(source.dataSourceName) [\((source.supportedPolarPatterns ?? []).map(\.rawValue).joined(separator: ", "))]"
            }
            let place = position.map { " at the \($0.rawValue)" } ?? ""
            log.notice("No stereo data source\(place, privacy: .public), recording mono: mode \(session.mode.rawValue, privacy: .public), sources \(offered.joined(separator: "; "), privacy: .public)")
            return false
        }
        do {
            try source.setPreferredPolarPattern(.stereo)
            try port.setPreferredDataSource(source)
            log.info("Recording stereo from the \(source.dataSourceName, privacy: .public) data source")
            return true
        } catch {
            log.notice("Setting up stereo failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Channel count and stereo orientation are applied once active so maximumInputNumberOfChannels reflects the polar pattern
    private func applyStereoChannelSettings(_ config: CaptureConfig, session: AVAudioSession) {
        do {
            let desired = min(2, session.maximumInputNumberOfChannels)
            if desired > 0 && session.inputNumberOfChannels != desired {
                try session.setPreferredInputNumberOfChannels(desired)
            }
            try session.setPreferredInputOrientation(config.stereoOrientation)
        } catch {
            log.notice("Setting stereo channels failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Every change of the system input mute plays the system's mute tone, which ignores the Ring/Silent
    /// switch, so other inputs stay unmuted and the app's mute alone silences the stream
    /// The system zeroes the samples while muted, the stream is silent then anyway
    func syncSystemMute() {
        let muted = appMuted && Self.recordsFromBluetooth
        guard AVAudioApplication.shared.isInputMuted != muted else { return }
        do {
            try AVAudioApplication.shared.setInputMuted(muted)
        } catch {
            log.notice("Setting the system input mute failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Headsets that have a stem or button to mute with, high quality AirPods recording included
    static var recordsFromBluetooth: Bool {
        guard let port = AVAudioSession.sharedInstance().currentRoute.inputs.first else { return false }
        if #available(iOS 26, *), port.bluetoothMicrophoneExtension != nil { return true }
        return [.bluetoothHFP, .bluetoothLE, .bluetoothA2DP].contains(port.portType)
    }

    func observeSession() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: notificationQueue) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            switch type {
            case .began: self?.interruptionBegan()
            // Recording resumes whether or not the system suggests it, that is what the user started
            case .ended: self?.scheduleRestart(force: true)
            @unknown default: break
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: notificationQueue) { [weak self] _ in
            self?.scheduleRestart(force: true)
        })
        observers.append(center.addObserver(forName: AVAudioApplication.inputMuteStateChangeNotification, object: nil, queue: notificationQueue) { [weak self] note in
            // Off Bluetooth the only changes are ours, unmuting the system while the app stays muted
            guard let muted = note.userInfo?[AVAudioApplication.muteStateKey] as? Bool, Self.recordsFromBluetooth else { return }
            self?.onEvent?(.systemMute(muted))
        })
        // Putting AirPods on or taking them off decides whether the system mute follows the app's
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: notificationQueue) { [weak self] _ in
            self?.syncSystemMute()
        })
    }
}
