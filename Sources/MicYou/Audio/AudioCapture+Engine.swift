// SPDX-License-Identifier: GPL-3.0-or-later

@preconcurrency import AVFoundation
import Foundation
import MicYouCore
import os

extension AudioCapture {
    private static let formatRetryAttempts = 3
    private static let formatRetryDelay: TimeInterval = 0.15

    func startEngine(_ config: CaptureConfig) throws {
        tearDownEngine()

        // A fresh engine avoids stale graph state after mediaServicesWereReset or voice processing changes
        let engine = AVAudioEngine()
        self.engine = engine

        do {
            let input = engine.inputNode
            if input.isVoiceProcessingEnabled != config.voiceProcessing {
                try input.setVoiceProcessingEnabled(config.voiceProcessing)
            }
            let inputFormat = try waitForValidInputFormat(on: input)

            let built = try Self.makeConverter(
                from: inputFormat,
                targetSampleRate: config.sampleRate,
                targetChannels: config.channels
            )
            tapState.withLock {
                $0.converter = built.converter
                $0.outputFormat = built.outputFormat
                $0.targetSampleRate = config.sampleRate
                $0.targetChannels = config.channels
                $0.upmix = built.upmix
            }

            let frames = max(AVAudioFrameCount(128), AVAudioFrameCount(inputFormat.sampleRate / 50))
            // Passing nil uses the bus's live native format instead of failing with kAudioUnitErr_FormatNotSupported
            // when the hardware IO format changes asynchronously (e.g. Bluetooth HFP or multi-mic route switches)
            input.installTap(onBus: 0, bufferSize: frames, format: nil) { [weak self] buffer, _ in
                self?.process(buffer)
            }
            tapInstalled = true

            // Fires when the input hardware changes, for example a headset is plugged in
            engineObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: engine,
                queue: notificationQueue
            ) { [weak self] _ in
                self?.scheduleRestart()
            }

            engine.prepare()
            try engine.start()

            // The port type rather than the port name, Bluetooth names often carry the owner's name
            let route = AVAudioSession.sharedInstance().currentRoute.inputs.first
            var port = route?.portType.rawValue ?? "none"
            if #available(iOS 26, *), route?.bluetoothMicrophoneExtension?.highQualityRecording.isEnabled == true {
                port += " in high quality"
            }
            log.info("Capture started: \(port, privacy: .public) at \(Int(inputFormat.sampleRate)) Hz x\(inputFormat.channelCount), sending \(Int(config.sampleRate)) Hz x\(config.channels)")
        } catch {
            tearDownEngine()
            throw error
        }
    }

    func tearDownEngine() {
        if let engineObserver {
            NotificationCenter.default.removeObserver(engineObserver)
            self.engineObserver = nil
        }
        guard let engine else { return }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        engine.stop()
        engine.reset()
        self.engine = nil
    }

    /// Retries briefly on the capture queue when the hardware format is momentarily 0 Hz / 0 ch during a route transition
    private func waitForValidInputFormat(on input: AVAudioInputNode) throws -> AVAudioFormat {
        for attempt in 0..<Self.formatRetryAttempts {
            let outputFormat = input.outputFormat(forBus: 0)
            let hwFormat = input.inputFormat(forBus: 0)
            if outputFormat.sampleRate > 0, outputFormat.channelCount > 0,
               hwFormat.sampleRate > 0, hwFormat.channelCount > 0 {
                return outputFormat
            }
            if attempt + 1 < Self.formatRetryAttempts {
                log.notice("Input hardware format not ready (out \(Int(outputFormat.sampleRate)) Hz x\(outputFormat.channelCount), in \(Int(hwFormat.sampleRate)) Hz x\(hwFormat.channelCount)), retrying")
                Thread.sleep(forTimeInterval: Self.formatRetryDelay)
            }
        }
        throw CaptureError.noInput
    }

    private static func makeConverter(
        from inputFormat: AVAudioFormat,
        targetSampleRate: Double,
        targetChannels: AVAudioChannelCount
    ) throws -> (converter: AVAudioConverter, outputFormat: AVAudioFormat, upmix: Bool) {
        // Convert at most the channels the hardware has, mono is duplicated by hand
        let convertChannels = min(targetChannels, inputFormat.channelCount)
        guard
            convertChannels > 0,
            let converted = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: targetSampleRate,
                channels: convertChannels,
                interleaved: true
            ),
            let converter = AVAudioConverter(from: inputFormat, to: converted)
        else { throw CaptureError.converterUnavailable }
        converter.downmix = inputFormat.channelCount > convertChannels
        converter.sampleRateConverterQuality = AVAudioQuality.high.rawValue
        return (converter, converted, convertChannels < targetChannels)
    }

    /// Coalesces bursts of notifications, forced restarts, after an interruption ends or on request, always run
    func scheduleRestart(force: Bool = false) {
        // The microphone belongs to someone else until the interruption ends
        if isInterrupted && !force { return }
        restartForced = restartForced || force
        pendingRestart?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.restart() }
        pendingRestart = work
        queue.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func restart() {
        let forced = restartForced
        restartForced = false
        guard isRunning, let config else { return }
        // A hardware change stops the engine, a still running one only saw our own session setup
        // A time window would also swallow a real change right after a restart and leave capture dead
        if !forced && engine?.isRunning == true { return }
        tearDownEngine()
        do {
            try configureSession(config)
            try startEngine(config)
            if isInterrupted {
                isInterrupted = false
                log.info("Capture resumed")
                onEvent?(.resumed)
            }
        } catch {
            // Starting to record from the background is not allowed, the app tries again once it is opened
            log.error("Restarting capture failed: \(String(describing: error), privacy: .public)")
            isInterrupted = true
            onEvent?(.resumeFailed)
        }
    }

    func interruptionBegan() {
        guard isRunning, !isInterrupted else { return }
        pendingRestart?.cancel()
        pendingRestart = nil
        restartForced = false
        isInterrupted = true
        log.notice("Capture interrupted")
        onEvent?(.interrupted)
    }

    private func process(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0, buffer.format.channelCount > 0 else { return }
        let snapshot = tapState.withLock { $0 }
        guard let handler = snapshot.handler else { return }

        var converter = snapshot.converter
        var format = snapshot.outputFormat
        var upmix = snapshot.upmix
        // Rebuild on the fly if the nil-format tap delivers a new hardware format after a route change
        if converter == nil || converter?.inputFormat != buffer.format {
            guard let rebuilt = try? Self.makeConverter(
                from: buffer.format,
                targetSampleRate: snapshot.targetSampleRate,
                targetChannels: snapshot.targetChannels
            ) else { return }
            converter = rebuilt.converter
            format = rebuilt.outputFormat
            upmix = rebuilt.upmix
            tapState.withLock {
                $0.converter = rebuilt.converter
                $0.outputFormat = rebuilt.outputFormat
                $0.upmix = rebuilt.upmix
            }
        }
        guard let converter, let format else { return }

        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let out = outputBuffer(format: format, capacity: capacity) else { return }

        var error: NSError?
        let status = converter.convert(to: out, feeding: buffer, error: &error)
        // Interleaved float, so channel 0 points at the whole buffer
        guard status != .error, out.frameLength > 0, let samples = out.floatChannelData?[0] else { return }

        let count = Int(out.frameLength) * Int(format.channelCount)
        processor.configure(sampleRate: format.sampleRate)
        let result = processor.process(
            UnsafeBufferPointer(start: samples, count: count),
            gain: snapshot.gain,
            channels: Int(format.channelCount),
            duplicate: upmix
        )
        handler(result.pcm, result.level, result.limited)
    }

    /// A converter output buffer, allocated again only when the format changes or a block is larger than before
    private func outputBuffer(format: AVAudioFormat, capacity: AVAudioFrameCount) -> AVAudioPCMBuffer? {
        if let converted, converted.format == format, converted.frameCapacity >= capacity {
            converted.frameLength = 0
            return converted
        }
        converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)
        return converted
    }
}
