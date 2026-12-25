// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouCore
import MicYouShared
import SwiftUI

/// The live session: elapsed time, input level, stream facts and input gain
/// Every phase uses the same layout, only the contents of each slot change, so nothing jumps while connecting or reconnecting
struct SessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var gainAdviceTaps = 0
    /// Two columns in landscape on iPad: time and level on the left, stream facts and gain on the right
    let isWide: Bool

    var body: some View {
        Group {
            if isWide {
                HStack(spacing: HomeLayout.columnSpacing) {
                    VStack(spacing: 24) {
                        header
                        levelSlot
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 24) {
                        details
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 24) {
                    Spacer(minLength: 0)
                    header
                    levelSlot
                    details
                    Spacer(minLength: 0)
                }
            }
        }
        .adaptiveAnimation(value: model.phase)
        .adaptiveAnimation(value: model.isMuted)
        .adaptiveAnimation(value: model.notice)
        .adaptiveAnimation(value: model.captureStatus)
        .adaptiveAnimation(value: model.gainAdvice)
        .sensoryFeedback(.selection, trigger: gainAdviceTaps)
    }

    /// Where the audio goes and how long it has been going
    private var header: some View {
        VStack(spacing: 6) {
            target
            ElapsedTime(since: model.streamingSince, isLive: model.phase == .streaming, isLarge: isWide)
        }
    }

    /// A message, the stream facts and input gain
    @ViewBuilder
    private var details: some View {
        if let notice = model.notice {
            NoticeCard(text: notice, kind: .info) {
                withAnimation(reduceMotion ? nil : Motion.state) { model.notice = nil }
            }
            .adaptiveTransition(.notice)
        }
        StreamStats()
            .opacity(model.phase == .streaming ? 1 : 0.5)
        InputGainControl()
            .padding(16)
            .background(.card, in: .rect(cornerRadius: SurfaceMetrics.tileRadius, style: .continuous))
    }

    @ViewBuilder
    private var target: some View {
        if let name = model.connectedName {
            Label {
                Text(L10n.Common.joined([name, model.remoteAddress == name ? "" : model.remoteAddress ?? ""]))
                    .contentTransition(.opacity)
            } icon: {
                Image(systemName: model.streamConfig?.link.isUSB == true ? "cable.connector" : "desktopcomputer")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    /// The meter, or the connecting/retry progress, in a slot of fixed minimum height
    private var levelSlot: some View {
        VStack(spacing: 8) {
            switch model.phase {
            case .connecting:
                ConnectingProgress()
                    .adaptiveTransition(.opacity)
            case .reconnecting(let attempt):
                ReconnectProgress(attempt: attempt)
                    .adaptiveTransition(.opacity)
                caption(L10n.Status.reconnectDetail, systemImage: "antenna.radiowaves.left.and.right", color: .blue)
            default:
                LevelMeterView(
                    audioLevel: isLive ? model.audioLevel : .silence,
                    isClipping: isLive && model.isClipping
                )
                .opacity(model.isMuted || model.captureStatus != .running ? 0.4 : 1)
                .adaptiveTransition(.opacity)
                switch model.captureStatus {
                case .interrupted:
                    caption(L10n.Status.interruptedDetail, systemImage: "pause.fill", color: .yellow)
                    // Not every interruption reports its end
                    resumeButton
                case .resumeFailed:
                    caption(L10n.Status.resumeFailedDetail, systemImage: "exclamationmark.triangle.fill", color: .red)
                    resumeButton
                case .running:
                    if model.isMuted {
                        caption(settings.pushToTalk ? L10n.Status.pushToTalkDetail : L10n.Status.mutedDetail,
                                systemImage: "mic.slash.fill", color: .orange)
                    } else if let advice = model.gainAdvice {
                        gainAdviceCaption(advice)
                    } else {
                        MeterScale(isStereo: model.audioLevel.isStereo)
                    }
                }
            }
        }
        .frame(minHeight: 112, alignment: .top)
    }

    /// Takes the place of the scale, with a button that moves the gain slider below one step
    @ViewBuilder
    private func gainAdviceCaption(_ advice: GainAdvisor.Advice) -> some View {
        switch advice {
        case .lower:
            caption(L10n.Status.tooLoud, systemImage: "exclamationmark.triangle.fill", color: .red)
        case .raise:
            caption(L10n.Status.tooQuiet, systemImage: "speaker.wave.1.fill", color: .blue)
        }
        Button(advice == .lower ? L10n.Status.lowerGain : L10n.Status.raiseGain,
               systemImage: advice == .lower ? "minus" : "plus") {
            gainAdviceTaps += 1
            model.applyGainAdvice()
        }
        .glassButtonStyle()
        .controlSize(.small)
        .adaptiveTransition(.opacity)
    }

    private var resumeButton: some View {
        Button(L10n.Common.resume, systemImage: "arrow.clockwise") {
            model.resumeCapture()
        }
        .glassButtonStyle()
        .controlSize(.small)
        .adaptiveTransition(.opacity)
    }

    /// Audio is reaching the computer
    private var isLive: Bool {
        model.phase == .streaming && !model.isMuted && model.captureStatus == .running
    }

    private func caption(_ text: String, systemImage: String, color: Color) -> some View {
        Label {
            Text(text)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(color)
        }
        .font(.footnote)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .adaptiveTransition(.opacity)
    }
}
