// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouCore
import MicYouShared
import SwiftUI

/// Phase of the session as a glass capsule with a colored dot
struct StatusPill: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if isWaiting {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(tint)
                } else {
                    Circle()
                        .fill(tint)
                        .frame(width: 8, height: 8)
                }
            }
            .adaptiveTransition(.scale(scale: 0.5).combined(with: .opacity))
            // Rolls the attempt count instead of fading the whole label
            Text(title)
                .contentTransition(.numericText())
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 14)
        .frame(minHeight: 36)
        .glassSurface(in: .capsule, interactive: false, fallback: tint.opacity(0.15))
        // The capsule resizes with the label, both animate together
        .adaptiveAnimation(value: title)
        .adaptiveAnimation(value: tint)
        .accessibilityElement(children: .combine)
    }

    private var isWaiting: Bool {
        model.phase != .streaming
    }

    private var tint: Color { model.statusTint }

    private var title: String { model.statusTitle }
}

extension AppModel {
    /// Color of the session phase, shared by the status pill and the dim screen
    var statusTint: Color {
        switch phase {
        case .streaming: captureStatus != .running ? .yellow : isMuted ? .orange : .green
        default: .blue
        }
    }

    var statusTitle: String {
        switch phase {
        case .streaming:
            captureStatus != .running ? L10n.Status.interrupted : isMuted ? L10n.Status.muted : L10n.Status.streaming
        case .reconnecting(let attempt): L10n.Status.reconnectingAttempt(attempt, of: AppModel.maxReconnectAttempts)
        default: L10n.Status.connecting
        }
    }
}

/// Large elapsed time, dimmed until audio flows again
struct ElapsedTime: View {
    let since: Date?
    let isLive: Bool
    /// Bigger in the two column layout, where the time has a column of its own
    var isLarge = false
    /// Follows Dynamic Type, the minimum scale factor still fits long sessions on one line
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 76

    var body: some View {
        // One view for every state, so starting the clock does not swap views
        // Ticks on the second boundaries of the stream, not of the moment the view appeared
        TimelineView(.periodic(from: since ?? .now, by: 1)) { context in
            let text = Self.elapsed(from: since ?? context.date, to: context.date)
            // Not Text(timerInterval:), which may claim more width than it shows
            Text(text)
                .contentTransition(.numericText(countsDown: false))
                .adaptiveAnimation(.smooth(duration: 0.35), value: text)
        }
        .font(.system(size: isLarge ? size * 1.4 : size, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(isLive ? .primary : .tertiary)
        .accessibilityLabel(L10n.Status.duration)
    }

    /// "0:06", "12:34" or "1:02:03"
    static func elapsed(from start: Date, to now: Date) -> String {
        DurationFormat.elapsed(from: start, to: now)
    }
}

/// Gentle sequential pulse shown while the initial handshake is in flight
struct ConnectingProgress: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var shouldAnimate: Bool {
        scenePhase == .active && !reduceMotion
    }

    var body: some View {
        Group {
            if shouldAnimate {
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(.blue)
                            .frame(width: 8, height: 8)
                            .phaseAnimator([0, 1, 2]) { content, active in
                                content
                                    .scaleEffect(active == index ? 1.25 : 0.85)
                                    .opacity(active == index ? 1 : 0.28)
                            } animation: { _ in
                                Motion.pulse
                            }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle()
                            .fill(.blue.opacity(0.45))
                            .frame(width: 8, height: 8)
                    }
                }
            }
        }
        .frame(maxWidth: 264)
        .frame(height: 62)
        .accessibilityElement()
        .accessibilityLabel(L10n.Status.connecting)
    }
}

/// One bar per reconnect attempt, filled up to the current one
struct ReconnectProgress: View {
    let attempt: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...AppModel.maxReconnectAttempts, id: \.self) { index in
                let bar = Capsule()
                    .fill(index <= attempt ? AnyShapeStyle(.blue) : AnyShapeStyle(.fill.tertiary))
                    .frame(height: 6)
                // The current attempt breathes, so the long waits between retries do not look frozen
                if index == attempt && !reduceMotion && scenePhase == .active {
                    bar.phaseAnimator([1, 0.35]) { content, opacity in
                        content.opacity(opacity)
                    } animation: { _ in
                        Motion.pulse
                    }
                } else {
                    bar
                }
            }
        }
        .frame(maxWidth: 264)
        // Same height as the meter it replaces
        .frame(height: 62)
        .accessibilityElement()
        .accessibilityLabel(L10n.Status.reconnectingAttempt(attempt, of: AppModel.maxReconnectAttempts))
    }
}
