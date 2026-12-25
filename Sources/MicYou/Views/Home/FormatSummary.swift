// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouCore
import MicYouShared
import SwiftUI

/// Codec, sample rate and transport for the next stream, tapping the card opens the settings
struct FormatSummary: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Home.formatHeader)
                .font(.footnote)
                .foregroundStyle(.secondary)

            Button(action: action) {
                HStack(spacing: 0) {
                    tile(codec, codecDetail)
                    Divider()
                    tile(L10n.Unit.kHz(sampleRate), StreamText.channels(settings.stereo ? 2 : 1))
                    Divider()
                    tile(transport, transportDetail)
                    // Opens the settings like the computer card opens the picker
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 14)
                }
                // Vertical dividers take all the height offered, keep the row at the height of its text
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
                .glassSurface(in: .rect(cornerRadius: SurfaceMetrics.cardRadius, style: .continuous))
                .contentShape(.rect(cornerRadius: SurfaceMetrics.cardRadius))
                .contentTransition(.opacity)
                .adaptiveAnimation(value: summaryKey)
            }
            .buttonStyle(.surface)
            .tourTarget(.format)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.Home.formatHeader)
            .accessibilityValue(L10n.Common.joined([codec, codecDetail, L10n.Unit.kHz(sampleRate), transport, transportDetail]))
            .accessibilityHint(L10n.Common.settings)
            .accessibilityAddTraits(.isButton)
        }
    }

    private var summaryKey: String {
        "\(codec)|\(codecDetail)|\(sampleRate)|\(settings.stereo)|\(transport)|\(transportDetail)"
    }

    private func tile(_ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.subheadline.weight(.semibold))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .monospacedDigit()
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sampleRate: Int { settings.streamSampleRate }

    private var codec: String { settings.codec.shortName }

    /// PCM shows its raw 16 bit rate so the bandwidth difference is visible
    private var codecDetail: String {
        L10n.Unit.kbps(settings.streamOptions.audioBitrate / 1000)
    }

    /// USB only carries TCP, whatever the transport setting says
    private var transport: String {
        model.selection == .usb ? TransportMode.tcp.shortName : settings.transport.shortName
    }

    private var transportDetail: String {
        if model.selection == .usb { return L10n.Home.usbName }
        return switch settings.transport {
        case .tcpUDP: settings.fecEnabled ? L10n.Status.fec : settings.transport.title
        case .tcp: settings.transport.title
        }
    }
}
