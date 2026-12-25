// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MicYouCore
import os

/// Hands PCM from the capture thread to the current session and throttles level updates
/// The session is swapped on reconnect while capture keeps running
final class SessionSink: Sendable {
    private struct State: Sendable {
        var session: StreamSession?
        var peak: AudioLevel = .silence
        var limited = false
        var lastPost: TimeInterval = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let postInterval: TimeInterval = 1.0 / 30

    func set(_ session: StreamSession?) {
        state.withLock { $0.session = session }
    }

    /// Returns the loudest block level about 30 times per second, the meter view smooths it per frame,
    /// with whether any block since the last one was limited
    func push(_ pcm: Data, level: AudioLevel, limited: Bool) -> (level: AudioLevel, limited: Bool)? {
        let (session, value): (StreamSession?, (level: AudioLevel, limited: Bool)?) = state.withLock { state in
            state.peak = state.peak.combined(with: level)
            state.limited = state.limited || limited
            let now = ProcessInfo.processInfo.systemUptime
            var value: (level: AudioLevel, limited: Bool)?
            if now - state.lastPost >= postInterval {
                state.lastPost = now
                value = (state.peak, state.limited)
                state.peak = .silence
                state.limited = false
            }
            return (state.session, value)
        }
        session?.push(pcm)
        return value
    }
}
