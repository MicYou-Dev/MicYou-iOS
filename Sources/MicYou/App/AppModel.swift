// SPDX-License-Identifier: GPL-3.0-or-later

import AVFoundation
import Foundation
import MicYouCore
import MicYouProtocol
import MicYouShared
import Network
import Observation
import UIKit
import os

struct ConnectionFailure: Equatable {
    enum Recovery: Equatable {
        case openSettings
        case chooseComputer
    }

    var message: String
    var recovery: Recovery?

    init(_ message: String, recovery: Recovery? = nil) {
        self.message = message
        self.recovery = recovery
    }
}

enum ConnectionPhase: Equatable {
    case idle
    case connecting
    case streaming
    case reconnecting(attempt: Int)
    case failed(ConnectionFailure)
}

/// Whether audio is reaching the stream while connected
enum CaptureStatus: Equatable {
    case running
    /// A call or another app has the microphone, capture restarts when it is done
    case interrupted
    /// Restarting failed, for example because recording cannot start in the background
    case resumeFailed
}

/// Where to connect: a Bonjour result, a typed address or the USB cable
enum ServerSelection: Hashable {
    case discovered(name: String)
    case manual
    /// The desktop in USB mode connects through usbmuxd
    case usb
}

/// App wide state, also used by intents and deep links
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()
    static let reconnectPolicy = ReconnectPolicy.standard
    static var maxReconnectAttempts: Int { reconnectPolicy.maxAttempts }

    let settings = AppSettings.shared
    let browser = ServerBrowser()
    let updates = UpdateChecker(settings: AppSettings.shared)
    let network = NetworkMonitor()

    var phase: ConnectionPhase = .idle
    var isMuted = false {
        // Mirrored to the system input mute, which a press on the AirPods stem toggles
        didSet { if isMuted != oldValue { capture.setSystemMuted(isMuted) } }
    }
    /// Latest input level in dBFS, mono or independent stereo channels
    var audioLevel = AudioLevel.silence
    /// True when the latest throttled meter window triggered the peak limiter
    var isClipping = false
    /// A gain that would suit the input better, while audio is reaching the computer
    var gainAdvice: GainAdvisor.Advice?
    var throughput = 0
    /// Link quality reported by the desktop, nil until it sends some, older desktops never do
    var linkStats: StatsMessage?
    var remoteAddress: String?
    var activeFormat: AudioStreamFormat?
    var streamingSince: Date?
    var connectedName: String?
    /// The microphone in use, follows headsets coming and going
    var audioInput: AudioInputInfo?
    var captureStatus: CaptureStatus = .running
    /// A black screen covers the app while streaming, it keeps the display on but dark
    var isDimmed = false
    /// Microphones to pick from, refreshed when a picker appears and when devices come and go
    var inputOptions: [InputOption] = []
    /// One-off message, for example when Opus is not available
    var notice: String?
    var selection: ServerSelection {
        didSet {
            if case .discovered(let name) = selection { settings.lastServiceName = name } else { settings.lastServiceName = nil }
            settings.usbSelected = selection == .usb
            clearError()
        }
    }
    /// Voice processing of the running capture, which keeps going across reconnects
    var captureVoiceProcessing: Bool?

    @ObservationIgnored let log = Logger.micyou("model")
    @ObservationIgnored let capture = AudioCapture()
    @ObservationIgnored let sink = SessionSink()
    @ObservationIgnored let liveActivity = LiveActivityController()
    @ObservationIgnored var session: StreamSession?
    @ObservationIgnored var sessionToken: UUID?
    @ObservationIgnored var currentConfig: StreamConfig?
    @ObservationIgnored var reconnectTask: Task<Void, Never>?
    @ObservationIgnored var hasStreamed = false
    @ObservationIgnored var gainAdvisor = GainAdvisor()
    /// Set while capture is running or starting, a stale start that fails later is ignored
    @ObservationIgnored var captureToken: UUID?
    /// Identifies the current connect, so one that waited on the permission prompt can tell it was superseded
    @ObservationIgnored var connectToken: UUID?
    /// Connect on launch is considered once per process
    @ObservationIgnored var launchHandled = false
    /// A link or shortcut opened the app, it decides whether to connect
    @ObservationIgnored var openedByLink = false

    init() {
        selection = settings.usbSelected ? .usb : settings.lastServiceName.map { .discovered(name: $0) } ?? .manual
        liveActivity.endStale()
        // The Live Activity shows the microphone in use, so follow headsets coming and going
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshSideEffects()
                // Only once a picker has asked, listing inputs sets the session category
                if !self.inputOptions.isEmpty { self.refreshInputOptions() }
            }
        }
        // Swiping the app away kills the process, the system keeps the activity unless it is ended first
        // Sent while streaming because the audio background mode keeps the app running rather than suspended
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            LiveActivityController.endAllBeforeExit()
        }
        network.onChange = { [weak self] status in self?.networkChanged(status) }
    }

    var isActive: Bool {
        switch phase {
        case .connecting, .streaming, .reconnecting: true
        case .idle, .failed: false
        }
    }

    /// Display name of the current selection, nil when nothing usable is selected
    var selectedName: String? {
        switch selection {
        case .discovered(let name):
            // Usable before the search finds it again, the connection resolves the name itself
            return ServiceName.displayName(name)
        case .manual:
            return settings.manualTarget?.host
        case .usb:
            return L10n.Home.usbName
        }
    }

    var canConnect: Bool { selectedName != nil }

    /// Settings of the running stream, edits in AppSettings only apply to the next one
    var streamConfig: StreamConfig? { isActive ? currentConfig : nil }

    /// The running capture uses voice processing, which is what system microphone modes apply to
    var isVoiceProcessingActive: Bool { captureVoiceProcessing == true }

    /// The running stream was started with settings that have changed since
    var hasPendingChanges: Bool {
        guard isActive, let config = currentConfig else { return false }
        let voiceProcessingChanged = captureVoiceProcessing.map { $0 != settings.voiceProcessing } ?? false
        return config.options.differs(from: settings.streamOptions(for: config.link)) || voiceProcessingChanged
    }

    /// The selected computer is reached over the network, but the phone is not on a local one
    var showsNetworkWarning: Bool {
        network.warns(overUSB: selection == .usb)
    }

    /// The app came to the foreground
    func didBecomeActive() {
        browser.start()
        // Recording may not restart from the background, so a resume that failed there is tried again now
        // A running interruption is left alone, a call still holds the microphone and ends it by itself
        if captureStatus == .resumeFailed { resumeCapture() }
        connectOnLaunchIfNeeded()
        updates.checkIfDue()
    }

    func handle(_ link: DeepLink) {
        openedByLink = true
        switch link {
        case .connect: Task { await connect() }
        case .disconnect: disconnect()
        case .toggle: toggleConnection()
        case .mute: setMuted(true)
        case .unmute: setMuted(false)
        case .toggleMute: toggleMute()
        }
    }

    func clearError() {
        if case .failed = phase { phase = .idle }
    }

    private func connectOnLaunchIfNeeded() {
        guard !launchHandled else { return }
        launchHandled = true
        // Not before the introduction has been seen, the first connection is part of it
        guard settings.autoConnect, settings.welcomeShown, settings.tourShown else { return }
        Task {
            // A link from Shortcuts or the Live Activity arrives right after launch and wins
            try? await Task.sleep(for: .milliseconds(500))
            guard !openedByLink, phase == .idle, canConnect else { return }
            log.info("Connecting on launch")
            await connect()
        }
    }
}
