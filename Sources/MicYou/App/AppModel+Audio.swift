// SPDX-License-Identifier: GPL-3.0-or-later

import AVFoundation
import Foundation
import MicYouCore
import UIKit
import os

extension AppModel {
    private static let gainAdviceStep = 6.0

    /// Asks capture to try again, for an interruption that never reported its end or a restart that failed
    func resumeCapture() {
        guard isActive, captureStatus != .running else { return }
        capture.resume()
    }

    /// Applies immediately while streaming, capture restarts on the new route
    func setHighQualityBluetooth(_ value: Bool) {
        settings.highQualityBluetooth = value
        capture.setHighQualityBluetooth(value)
    }

    func setMuted(_ value: Bool) {
        guard isMuted != value else { return }
        log.info("\(value ? "Muted" : "Unmuted", privacy: .public)")
        isMuted = value
        session?.setMuted(value, notifyPeer: true)
        refreshSideEffects()
    }

    func toggleMute() {
        setMuted(!isMuted)
    }

    /// Applies immediately while streaming
    func setInputGain(_ dB: Double) {
        settings.inputGainDB = dB
        capture.setGain(dB: dB)
        // Measured with the old gain
        resetGainAdvice()
    }

    /// Moves the gain one step the way the advice points
    func applyGainAdvice() {
        guard let advice = gainAdvice else { return }
        let range = AppSettings.inputGainRange
        let step = advice == .lower ? -Self.gainAdviceStep : Self.gainAdviceStep
        log.info("Gain \(advice == .lower ? "lowered" : "raised", privacy: .public) on advice")
        setInputGain(min(max(settings.inputGainDB + step, range.lowerBound), range.upperBound))
    }

    func resetGainAdvice() {
        gainAdvisor.reset()
        gainAdvice = nil
    }

    /// No audio arrives for now, the meter drops and the gain advice starts over
    func clearLevel() {
        audioLevel = .silence
        isClipping = false
        resetGainAdvice()
    }

    /// Applies immediately while streaming
    func setInput(_ preference: InputPreference) {
        log.info("Input set to \(preference.anonymized, privacy: .public)")
        settings.input = preference
        capture.setInput(preference)
    }

    /// The options for the input pickers, the saved choice included even while its device is away
    var inputChoices: [InputOption] {
        let options = inputOptions.isEmpty ? [.automatic] : inputOptions
        if options.contains(where: { $0.preference == settings.input }) { return options }
        return options + [.unavailable(settings.input)]
    }

    func refreshInputOptions() {
        let capture = self.capture
        Task {
            let ports = await capture.inputPorts()
            inputOptions = InputOption.list(ports)
        }
    }

    /// Turning push to talk on mutes a running stream until the talk button is held
    func setPushToTalk(_ value: Bool) {
        settings.pushToTalk = value
        if value && isActive { setMuted(true) }
    }

    /// The screen rotated, only iPad allows it
    func orientationChanged() {
        capture.setStereoOrientation(Self.stereoOrientation)
    }

    func startCaptureIfNeeded(_ config: StreamConfig) {
        guard captureToken == nil else { return }
        let token = UUID()
        captureToken = token
        captureVoiceProcessing = settings.voiceProcessing
        let sink = self.sink
        let captureConfig = CaptureConfig(
            sampleRate: Double(config.sampleRate),
            channels: AVAudioChannelCount(config.channels),
            voiceProcessing: settings.voiceProcessing,
            highQualityBluetooth: settings.highQualityBluetooth,
            input: settings.input,
            stereoOrientation: Self.stereoOrientation
        )
        capture.setGain(dB: settings.inputGainDB)
        let handler: AudioCapture.Handler = { [weak self] pcm, level, limited in
            if let meter = sink.push(pcm, level: level, limited: limited) {
                Task { @MainActor in self?.levelChanged(meter.level, limited: meter.limited) }
            }
        }
        let onEvent: AudioCapture.EventHandler = { [weak self] event in
            Task { @MainActor in self?.handle(event, token: token) }
        }
        // Applied once the session is active, push to talk starts muted
        capture.setSystemMuted(isMuted)
        // Starts on the capture queue, the main thread stays free for the connect animation
        let capture = self.capture
        Task { [weak self] in
            do {
                try await capture.start(captureConfig, handler: handler, onEvent: onEvent)
            } catch {
                // Disconnected or restarted while the start was pending
                guard let self, captureToken == token else { return }
                let recovery: ConnectionFailure.Recovery? = (error as? CaptureError) == .permissionDenied ? .openSettings : nil
                fail(ConnectionFailure(error.localizedDescription, recovery: recovery))
            }
        }
    }

    /// A meter update from capture, about 30 a second
    private func levelChanged(_ level: AudioLevel, limited: Bool) {
        guard isActive else { return }
        audioLevel = level
        isClipping = limited
        // Only audio that reaches the computer says anything about the gain
        guard phase == .streaming, !isMuted, captureStatus == .running else { return resetGainAdvice() }
        let advice = gainAdvisor.record(levelDB: level.peak, limited: limited, at: ProcessInfo.processInfo.systemUptime)
        let range = AppSettings.inputGainRange
        // Nothing to suggest once the slider is at its end
        let applicable = switch advice {
        case .lower: settings.inputGainDB > range.lowerBound
        case .raise: settings.inputGainDB < range.upperBound
        case nil: false
        }
        let shown = applicable ? advice : nil
        if shown != gainAdvice { gainAdvice = shown }
    }

    private func handle(_ event: AudioCapture.Event, token: UUID) {
        guard captureToken == token, isActive else { return }
        switch event {
        case .interrupted:
            captureStatus = .interrupted
            clearLevel()
        case .resumed:
            captureStatus = .running
        case .resumeFailed:
            captureStatus = .resumeFailed
            clearLevel()
        case .systemMute(let value):
            // Our own changes echo back with the value already set
            guard isMuted != value else { return }
            log.info("\(value ? "Muted" : "Unmuted", privacy: .public) by the system input mute")
            setMuted(value)
            return
        }
        refreshSideEffects()
    }

    /// The interface orientation as a stereo orientation, the two enums share their raw values
    private static var stereoOrientation: AVAudioSession.StereoOrientation {
        let scene = UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
        let orientation = scene?.effectiveGeometry.interfaceOrientation ?? .portrait
        return AVAudioSession.StereoOrientation(rawValue: orientation.rawValue) ?? .portrait
    }
}
