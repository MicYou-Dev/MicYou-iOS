// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Quality tier for link latency and packet loss reported by the desktop
public enum LinkHealth: Equatable, Sendable {
    case good
    case fair
    case poor

    /// Latency or round trip time in milliseconds
    public static func forLatency(ms: Int) -> LinkHealth {
        if ms < 80 { return .good }
        if ms < 180 { return .fair }
        return .poor
    }

    /// Packet loss ratio in 0...1
    public static func forPacketLoss(_ loss: Float) -> LinkHealth {
        guard loss.isFinite else { return .poor }
        if loss < 0.01 { return .good }
        if loss < 0.05 { return .fair }
        return .poor
    }
}
