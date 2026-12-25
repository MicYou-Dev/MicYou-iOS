// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MicYouShared
import UIKit

extension AppModel {
    func setDimmed(_ value: Bool) {
        isDimmed = value && isActive
        refreshSideEffects()
    }

    /// Long press actions on the app icon, refreshed with the connection and when the app leaves the screen
    func refreshQuickActions() {
        QuickActions.update(isActive: isActive, isMuted: isMuted, target: canConnect ? selectedName : nil)
    }

    func refreshSideEffects() {
        // A dimmed screen that turns itself off would only be a slower way to lock
        UIApplication.shared.isIdleTimerDisabled = (settings.keepScreenOn || isDimmed) && isActive
        refreshQuickActions()
        audioInput = isActive ? AudioInputInfo.current() : nil

        guard settings.liveActivity, isActive, let name = connectedName else {
            liveActivity.end()
            return
        }
        let activityPhase: StreamActivityAttributes.Phase
        var attempt = 0
        switch phase {
        case .streaming: activityPhase = captureStatus == .running ? .streaming : .interrupted
        case .reconnecting(let n): activityPhase = .reconnecting; attempt = n
        default: activityPhase = .connecting
        }
        var detail = ""
        if let format = activeFormat, let config = currentConfig {
            detail = StreamText.activityDetail(format, opusBitrate: config.opusBitrate, transport: config.transport)
        }
        let input = audioInput
        liveActivity.update(serverName: name, state: .init(
            phase: activityPhase,
            isMuted: isMuted,
            startedAt: streamingSince ?? .now,
            detail: detail,
            input: input?.name ?? "",
            inputSymbol: input?.symbol ?? "mic.fill",
            attempt: attempt,
            maxAttempts: Self.maxReconnectAttempts
        ))
    }
}
