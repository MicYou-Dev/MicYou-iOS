// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MicYouCore
import MicYouProtocol
import MicYouShared
import Network
import os

extension AppModel {
    func toggleConnection() {
        if isActive { disconnect() } else { Task { await connect() } }
    }

    func connect() async {
        guard !isActive else { return }
        notice = nil
        // A new connection starts live, push to talk starts silent and tells the computer right after the handshake
        // Reconnects and restarts keep the mute as it is
        isMuted = settings.pushToTalk
        // Claim the connecting state before awaiting so a second tap is ignored
        phase = .connecting
        await begin()
    }

    func disconnect() {
        if isActive { log.info("Disconnected") }
        stopStream()
        phase = .idle
        isDimmed = false
        refreshSideEffects()
    }

    /// Transitions directly to a failed state in one step so the UI and haptics never flicker through idle
    func fail(_ failure: ConnectionFailure) {
        stopStream()
        phase = .failed(failure)
        isDimmed = false
        refreshSideEffects()
    }

    /// Starts over with the current settings, the session screen and the Live Activity stay up meanwhile
    func restart() {
        guard isActive else { return }
        log.info("Restarting with the current settings")
        stopStream()
        phase = .connecting
        refreshSideEffects()
        Task { await begin() }
    }

    func begin() async {
        let token = UUID()
        connectToken = token
        // Before the permission prompt, which would otherwise be asked for nothing
        guard canConnect else {
            fail(ConnectionFailure(L10n.Failure.chooseTarget, recovery: .chooseComputer))
            return
        }
        guard await AudioCapture.requestPermission() else {
            if connectToken == token {
                fail(ConnectionFailure(CaptureError.permissionDenied.localizedDescription, recovery: .openSettings))
            }
            return
        }
        // Disconnect or a restart may have happened while the permission prompt was up
        guard connectToken == token, phase == .connecting else { return }
        guard let target = resolveTarget() else {
            fail(ConnectionFailure(L10n.Home.manualInvalid, recovery: .chooseComputer))
            return
        }
        let config = settings.streamConfig(link: target.link)
        let kind = switch selection {
        case .discovered: "nearby computer"
        case .manual: "address"
        case .usb: "USB"
        }
        log.info("Connecting to \(kind, privacy: .public) \(target.name): \(config.options.summary, privacy: .public)")
        currentConfig = config
        connectedName = target.name
        hasStreamed = false
        refreshSideEffects()
        openSession()
    }

    /// Ends the session and capture and clears what they reported, the caller sets the phase
    func stopStream() {
        connectToken = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        tearDownSession()
        captureToken = nil
        captureVoiceProcessing = nil
        capture.stop()
        streamingSince = nil
        activeFormat = nil
        remoteAddress = nil
        throughput = 0
        linkStats = nil
        clearLevel()
        captureStatus = .running
    }

    /// Back on the local network while waiting for the next attempt, which may still be seconds away
    func networkChanged(_ status: NetworkStatus) {
        guard status == .local, case .reconnecting = phase, session == nil, let config = currentConfig, !config.link.isUSB else { return }
        log.info("Network is back, reconnecting now")
        reconnectTask?.cancel()
        reconnectTask = nil
        openSession()
    }

    // MARK: Session lifecycle

    private struct Target {
        var link: StreamLink
        var name: String
    }

    private func resolveTarget() -> Target? {
        switch selection {
        case .discovered(let name):
            // Right after launch, for example from Shortcuts, the search has not found the computer yet
            let endpoint = browser.servers.first { $0.name == name }?.endpoint ?? DiscoveredServer.endpoint(for: name)
            return Target(link: .network(endpoint, preferIPv4: true), name: ServiceName.displayName(name))
        case .manual:
            guard let address = settings.manualTarget, let port = NWEndpoint.Port(rawValue: address.port) else { return nil }
            settings.rememberAddress(address)
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(address.host), port: port)
            return Target(link: .network(endpoint, preferIPv4: false), name: address.host)
        case .usb:
            // The desktop connects to the port it serves on, the same one the manual fields use
            guard let port = settings.validPort.flatMap(NWEndpoint.Port.init(rawValue:)) else { return nil }
            return Target(link: .usb(port: port), name: L10n.Home.usbName)
        }
    }

    private func openSession() {
        guard let config = currentConfig else { return }
        let token = UUID()
        sessionToken = token
        let session = StreamSession(config: config, muted: isMuted) { [weak self] event in
            Task { @MainActor in self?.handle(event, config: config, token: token) }
        }
        self.session = session
        sink.set(session)
        session.start()
    }

    private func tearDownSession() {
        sessionToken = nil
        sink.set(nil)
        session?.stop()
        session = nil
    }

    private func handle(_ event: StreamSession.Event, config: StreamConfig, token: UUID) {
        // Ignore late events from a session that was already replaced, tearing down clears the token
        guard token == sessionToken else { return }
        switch event {
        case .streaming(let remote, let format):
            let codec = format.codec == .opus ? "Opus" : "PCM"
            let reconnected = if case .reconnecting = phase { true } else { false }
            log.info("\(reconnected ? "Reconnected" : "Streaming", privacy: .public), sending \(codec, privacy: .public) \(format.sampleRate) Hz x\(format.channelCount)")
            reconnectTask = nil
            hasStreamed = true
            remoteAddress = remote
            activeFormat = format
            if streamingSince == nil { streamingSince = .now }
            phase = .streaming
            startCaptureIfNeeded(config)
            refreshSideEffects()
        case .remoteMute(let value):
            if isMuted != value {
                log.info("\(value ? "Muted" : "Unmuted", privacy: .public) by the computer")
                isMuted = value
                refreshSideEffects()
            }
        case .throughput(let bits):
            throughput = bits
        case .linkStats(let stats):
            linkStats = stats
        case .codecFallback:
            notice = L10n.Failure.opusUnavailable
            activeFormat?.codec = .pcm
        case .failed(let error):
            log.error("Session failed: \(String(describing: error), privacy: .public)")
            tearDownSession()
            scheduleReconnectOrFail(error)
        }
    }

    private func scheduleReconnectOrFail(_ error: StreamError) {
        let attempt: Int = if case .reconnecting(let n) = phase { n + 1 } else { 1 }
        let policy = Self.reconnectPolicy
        guard policy.shouldRetry(attempt: attempt, enabled: settings.autoReconnect, hasStreamed: hasStreamed, errorIsTransient: error.isTransient) else {
            log.notice("Not reconnecting, auto reconnect \(self.settings.autoReconnect ? "on" : "off", privacy: .public), attempt \(attempt)")
            let recovery: ConnectionFailure.Recovery? = error == .localNetworkDenied ? .openSettings : nil
            fail(ConnectionFailure(error.localizedDescription, recovery: recovery))
            return
        }
        // Capture keeps running so the app stays alive in the background while retrying
        phase = .reconnecting(attempt: attempt)
        throughput = 0
        linkStats = nil
        refreshSideEffects()
        let delay = policy.delay(beforeAttempt: attempt)
        log.notice("Reconnecting in \(Int(delay)) s, attempt \(attempt) of \(policy.maxAttempts)")
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, case .reconnecting = self.phase else { return }
            self.openSession()
        }
    }
}
