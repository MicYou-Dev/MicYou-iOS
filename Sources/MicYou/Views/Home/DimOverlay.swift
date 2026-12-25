// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouShared
import SwiftUI

/// A black screen over the session, the display stays on but an OLED panel draws almost nothing
/// Starts centered and drifts a little every minute so nothing burns in; double tap wakes the screen
/// while a dim mute button drifts alongside the clock for quick silencing (hidden in push-to-talk mode)
struct DimOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @State private var dimmedAt = Date.now

    /// Offsets cycled through once a minute, small enough that the clock still reads as centered
    private static let drift: [CGSize] = [
        .zero, CGSize(width: -16, height: -40), CGSize(width: 18, height: 32),
        CGSize(width: -10, height: 56), CGSize(width: 14, height: -60), CGSize(width: -20, height: 12),
    ]
    /// How long the wake hint stays before it fades
    private static let hintDuration: TimeInterval = 4

    var body: some View {
        ZStack {
            // Double tap avoids accidental wakes when setting the phone down or pocketing it
            Color.black
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture(count: 2) { model.setDimmed(false) }
                .accessibilityElement()
                .accessibilityLabel(L10n.Dim.button)
                .accessibilityHint(L10n.Dim.wake)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.setDimmed(false) }

            TimelineView(.periodic(from: dimmedAt, by: 1)) { context in
                let elapsed = context.date.timeIntervalSince(dimmedAt)
                let step = Int(elapsed / 60)
                VStack(spacing: 24) {
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(model.statusTint.opacity(0.7))
                                .frame(width: 6, height: 6)
                            Text(model.statusTitle)
                        }
                        .font(.footnote.weight(.medium))
                        Text(model.streamingSince.map { ElapsedTime.elapsed(from: $0, to: context.date) } ?? L10n.Status.waiting)
                            .font(.system(size: 64, weight: .light))
                            .monospacedDigit()
                        // Only needed at first, then it would just be more lit pixels
                        Text(L10n.Dim.wake)
                            .font(.caption)
                            .opacity(elapsed < Self.hintDuration ? 1 : 0)
                            .adaptiveAnimation(Motion.hintFade, value: elapsed < Self.hintDuration)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(.white.opacity(0.3))
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .combine)

                    if !settings.pushToTalk {
                        muteButton
                    }
                }
                .offset(Self.drift[step % Self.drift.count])
                .adaptiveAnimation(Motion.drift, value: step)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Lets touches through while it fades out, a quick tap on the dim button right after waking would land here
        .allowsHitTesting(model.isDimmed)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    private var muteButton: some View {
        let muted = model.isMuted
        let title = muted ? L10n.Common.unmute : L10n.Common.mute
        let symbol = muted ? "mic.slash.fill" : "mic.fill"
        let foreground = muted ? Color.orange.opacity(0.65) : Color.white.opacity(0.35)
        let fill = muted ? Color.orange.opacity(0.14) : Color.white.opacity(0.06)
        let stroke = muted ? Color.orange.opacity(0.35) : Color.white.opacity(0.14)
        return Button {
            model.toggleMute()
        } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.title3)
                .contentTransition(.magicReplace)
                .foregroundStyle(foreground)
                .frame(width: 52, height: 52)
                .background(fill, in: Circle())
                .overlay(Circle().strokeBorder(stroke, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: muted)
        .adaptiveAnimation(value: muted)
        .accessibilityLabel(title)
        .accessibilityAddTraits(muted ? .isSelected : [])
    }
}
