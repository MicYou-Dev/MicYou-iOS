// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouCore
import MicYouShared
import SwiftUI
import UIKit

/// The computer to use, the connect button and the format that will be sent
struct IdleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownRelease: AppRelease?
    /// Two columns in landscape on iPad: the cards on the left, the connect button on the right
    let isWide: Bool
    let openPicker: () -> Void
    let openSettings: () -> Void

    var body: some View {
        Group {
            if isWide {
                // The button lines up with the middle of the cards, the hint below it does not count
                HStack(alignment: .heroCenter, spacing: HomeLayout.columnSpacing) {
                    VStack(spacing: 20) {
                        targetCard
                        notice
                        FormatSummary(action: openSettings)
                    }
                    .frame(maxWidth: .infinity)
                    hero
                        .frame(maxWidth: .infinity)
                }
                .frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 20) {
                    targetCard
                    notice
                    Spacer(minLength: 16)
                    hero
                    Spacer(minLength: 16)
                    FormatSummary(action: openSettings)
                }
            }
        }
        .adaptiveAnimation(value: model.phase)
        .adaptiveAnimation(value: model.canConnect)
        .adaptiveAnimation(value: model.notice)
        .adaptiveAnimation(value: model.showsNetworkWarning)
        .adaptiveAnimation(value: model.updates.notice)
        .releaseNotesSheet($shownRelease)
    }

    private var targetCard: some View {
        TargetCard(action: openPicker)
            .tourTarget(.computer)
    }

    /// The most important of the error, a message, the network warning or an update
    @ViewBuilder
    private var notice: some View {
        if case .failed(let failure) = model.phase {
            NoticeCard(
                title: L10n.Status.failed,
                text: failure.message,
                kind: .error,
                action: recoveryAction(for: failure.recovery)
            ) {
                withAnimation(reduceMotion ? nil : Motion.state) { model.clearError() }
            }
            .adaptiveTransition(.notice)
        } else if let notice = model.notice {
            NoticeCard(text: notice, kind: .info) {
                withAnimation(reduceMotion ? nil : Motion.state) { model.notice = nil }
            }
            .adaptiveTransition(.notice)
        } else if model.showsNetworkWarning {
            NoticeCard(
                title: model.network.status == .offline ? L10n.Home.offline : L10n.Home.notOnWiFi,
                text: L10n.Home.networkText, kind: .info,
                action: (L10n.Home.useUSB, { withAnimation(reduceMotion ? nil : Motion.state) { model.selection = .usb } })
            ) {
                withAnimation(reduceMotion ? nil : Motion.state) { model.network.dismissWarning() }
            }
            .adaptiveTransition(.notice)
        } else if let release = model.updates.notice {
            let text = Diagnostics.distribution.isTestFlight ? L10n.Home.updateTestFlightText : L10n.Home.updateText
            NoticeCard(
                title: L10n.Home.updateTitle(release.version.description), text: text, kind: .info,
                action: (L10n.Home.viewUpdate, { view(release) })
            ) {
                withAnimation(reduceMotion ? nil : Motion.state) { model.updates.dismissNotice() }
            }
            .adaptiveTransition(.notice)
        }
    }

    private func recoveryAction(for recovery: ConnectionFailure.Recovery?) -> (String, () -> Void)? {
        switch recovery {
        case .openSettings:
            return (L10n.Common.openSettings, {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            })
        case .chooseComputer:
            return (L10n.Home.chooseComputer, openPicker)
        case nil:
            return nil
        }
    }

    private var hero: some View {
        VStack(spacing: 24) {
            HeroButton(
                title: heroTitle,
                cue: heroCue,
                cueSymbol: heroCueSymbol,
                systemImage: heroSymbol,
                isProminent: model.canConnect,
                action: heroAction
            )
            .tourTarget(.connect)
            .alignmentGuide(.heroCenter) { $0[VerticalAlignment.center] }
            // Kept in the layout while hidden so the button does not shift
            Text(L10n.Home.hint)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .opacity(showsHint ? 1 : 0)
                .accessibilityHidden(!showsHint)
        }
    }

    private func view(_ release: AppRelease) {
        release.show(notes: $shownRelease, openURL: openURL)
    }

    private var isFailed: Bool {
        if case .failed = model.phase { true } else { false }
    }

    private var showsHint: Bool { model.canConnect && !isFailed }

    private var heroTitle: String {
        !model.canConnect ? L10n.Home.chooseComputer : isFailed ? L10n.Common.retry : L10n.Common.connect
    }

    private var heroCue: String? {
        model.canConnect ? L10n.Home.tapToStart : L10n.Home.change
    }

    private var heroCueSymbol: String {
        model.canConnect ? "hand.tap.fill" : "chevron.right"
    }

    private var heroSymbol: String {
        !model.canConnect ? "desktopcomputer" : isFailed ? "arrow.clockwise" : "mic.fill"
    }

    private func heroAction() {
        if model.canConnect { model.toggleConnection() } else { openPicker() }
    }
}

private extension VerticalAlignment {
    /// The middle of the connect button in the two column layout, the middle of the view elsewhere
    enum HeroCenter: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }

    static let heroCenter = VerticalAlignment(HeroCenter.self)
}
