// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Formats live session durations without per-second DateFormatter overhead
public enum DurationFormat {
    /// "0:06", "12:34" or "1:02:03", clamped at zero when `now` precedes `start`
    public static func elapsed(from start: Date, to now: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(start)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        let sec = seconds < 10 ? "0\(seconds)" : "\(seconds)"
        if hours > 0 {
            let min = minutes < 10 ? "0\(minutes)" : "\(minutes)"
            return "\(hours):\(min):\(sec)"
        }
        return "\(minutes):\(sec)"
    }
}
