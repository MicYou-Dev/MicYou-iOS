// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouCore
import MicYouShared
import SwiftUI

/// Segmented input meter like a hardware LED bar, supporting both mono and stereo L/R channels
/// with a held peak readout and transient clipping indicator
struct LevelMeterView: View {
    /// Input level in dBFS, shown on a -60...0 dB scale
    var audioLevel: AudioLevel
    var isClipping = false
    var segments = 32
    @Environment(\.colorScheme) private var colorScheme
    @State private var leftBallistics = MeterBallistics()
    @State private var rightBallistics = MeterBallistics()
    /// Paused once the bar, peak and clip hold have settled, a silent or muted input then costs nothing
    @State private var isIdle = true
    @State private var clipHoldUntil: Date = .distantPast

    private static let clipHoldDuration: TimeInterval = 0.8

    var body: some View {
        // Redraws while the meter moves so it glides between the 30 Hz level updates
        // 60 Hz is plenty for 32 segments, ProMotion would otherwise draw it twice as often for nothing
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: isIdle)) { timeline in
            let left = leftBallistics.advance(to: audioLevel.left, at: timeline.date)
            let right = audioLevel.isStereo ? rightBallistics.advance(to: audioLevel.right, at: timeline.date) : left
            let clipActive = isClipping || timeline.date < clipHoldUntil
            let peakDB = max(left.peak, right.peak)
            let settled = left.isSettled && (!audioLevel.isStereo || right.isSettled) && !clipActive

            VStack(spacing: 6) {
                readoutRow(peakDB: peakDB, clipActive: clipActive)
                bars(left: left, right: right)
                    .frame(height: 44)
            }
            .onChange(of: settled) { _, done in
                if done { isIdle = true }
            }
        }
        .onChange(of: audioLevel, initial: true) { _, level in
            if !leftBallistics.isSettled(at: level.left) || (level.isStereo && !rightBallistics.isSettled(at: level.right)) {
                isIdle = false
            }
        }
        .onChange(of: isClipping) { _, clipping in
            if clipping {
                clipHoldUntil = Date.now.addingTimeInterval(Self.clipHoldDuration)
                isIdle = false
            }
        }
        .accessibilityElement()
        .accessibilityLabel(L10n.Status.inputLevel)
        // The meter bottoms out at its floor, silence would otherwise read as -160
        .accessibilityValue(L10n.Unit.dB(Int(max(audioLevel.peak, MeterBallistics.floor).rounded())))
    }

    private func readoutRow(peakDB: Float, clipActive: Bool) -> some View {
        HStack(spacing: 6) {
            Text(L10n.Status.clip)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.red, in: .capsule)
                .opacity(clipActive ? 1 : 0)
                .adaptiveAnimation(Motion.quick, value: clipActive)
            Spacer(minLength: 8)
            Text(peakDB <= MeterBallistics.floor + 0.5 ? "–" : L10n.Unit.dB(Int(peakDB.rounded())))
                .font(.caption2.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(clipActive ? .red : peakDB > -6 ? .orange : .secondary)
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func bars(left: MeterBallistics.Reading, right: MeterBallistics.Reading) -> some View {
        if audioLevel.isStereo {
            VStack(spacing: 4) {
                channelRow("L", reading: left)
                channelRow("R", reading: right)
            }
        } else {
            barCanvas(reading: left)
        }
    }

    private func channelRow(_ tag: String, reading: MeterBallistics.Reading) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: tag)
                .font(.caption2.weight(.semibold))
                .monospaced()
                .foregroundStyle(.secondary)
                .frame(width: 10, alignment: .leading)
                .accessibilityHidden(true)
            barCanvas(reading: reading)
        }
    }

    private func barCanvas(reading: MeterBallistics.Reading) -> some View {
        Canvas { context, size in
            let gap: CGFloat = 3
            let width = (size.width - gap * CGFloat(segments - 1)) / CGFloat(segments)
            let lit = segmentCount(for: reading.level)
            // The held peak stays lit as one segment above the bar
            let peak = segmentCount(for: reading.peak) - 1
            for index in 0..<segments {
                let rect = CGRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: size.height)
                let color = index < lit || (index == peak && peak >= lit) ? zoneColor(index) : Color(.tertiarySystemFill)
                context.fill(Path(roundedRect: rect, cornerRadius: min(3, width / 2)), with: .color(color))
            }
        }
    }

    private func segmentCount(for level: Float) -> Int {
        let fraction = CGFloat(max(0, min(1, (level + 60) / 60)))
        return Int((fraction * CGFloat(segments)).rounded())
    }

    /// Green up to -18 dB, amber/yellow to -6 dB, then red, judged by the top of each segment
    private func zoneColor(_ index: Int) -> Color {
        let top = Float(index + 1) / Float(segments) * 60 - 60
        if top <= -18 { return .green }
        if top <= -6 {
            // Pure yellow loses contrast on light backgrounds, deepen slightly to warm amber in light mode
            return colorScheme == .light ? Color(red: 0.88, green: 0.62, blue: 0.0) : .yellow
        }
        return .red
    }
}

/// dB marks under the meter at the zone boundaries
struct MeterScale: View {
    /// Aligns the scale with the bar canvas when stereo L/R labels offset the leading edge
    var isStereo = false
    private static let marks: [Float] = [-60, -18, -6, 0]
    /// Matches `channelRow`'s 10pt label width plus 6pt spacing
    private static let stereoLeadingInset: CGFloat = 16

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                ForEach(Self.marks, id: \.self) { mark in
                    let fraction = CGFloat((mark + 60) / 60)
                    Text(mark == 0 ? L10n.Unit.dB(0) : String(Int(mark)))
                        // Pins the first mark to the leading edge and the last to the trailing edge
                        .alignmentGuide(.leading) { $0.width * fraction - width * fraction }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, isStereo ? Self.stereoLeadingInset : 0)
        .font(.caption2)
        .monospacedDigit()
        .foregroundStyle(.tertiary)
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}
