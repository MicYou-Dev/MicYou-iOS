// SPDX-License-Identifier: GPL-3.0-or-later

import AVFoundation
import MicYouCore
import MicYouShared
import SwiftUI

/// Format, bitrate, transport, microphone and link quality of the stream, shown from the start of a connection
struct StreamStats: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @State private var micMode = AVCaptureDevice.activeMicrophoneMode
    @State private var showsMicModeHint = false

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                StatTile(label: L10n.Status.formatLabel, value: format)
                StatTile(label: L10n.Status.bitrate, value: L10n.Unit.kbps(model.throughput / 1000), isNumeric: true)
            }
            GridRow {
                StatTile(label: L10n.Status.transport, value: transport)
                // Tapping the microphone switches it, for example to the back microphone or a headset
                Menu {
                    Picker(L10n.Settings.input, selection: Binding(get: { settings.input }, set: { model.setInput($0) })) {
                        ForEach(model.inputChoices) { option in
                            Label(option.name, systemImage: option.symbol)
                                .tag(option.preference)
                        }
                    }
                } label: {
                    StatTile(label: L10n.Settings.microphone, value: model.audioInput?.name ?? "", accessory: "chevron.up.chevron.down")
                }
                .buttonStyle(.surface)
                .task { model.refreshInputOptions() }
            }
            // Desktops that measure the link report it once a second, older ones never do
            if let stats = model.linkStats {
                let latencyMs = stats.latencyMs > 0 ? Int(stats.latencyMs) : Int(stats.rttMs)
                let latencyHealth = LinkHealth.forLatency(ms: latencyMs)
                let lossHealth = LinkHealth.forPacketLoss(stats.packetLoss)
                GridRow {
                    // The desktop's estimate of the whole delay, its buffer included, desktops before it only know the round trip
                    StatTile(
                        label: stats.latencyMs > 0 ? L10n.Status.latency : L10n.Status.roundTrip,
                        value: L10n.Unit.ms(latencyMs),
                        isNumeric: true,
                        valueColor: latencyHealth.tint
                    )
                    StatTile(
                        label: L10n.Status.packetLoss,
                        value: Double(stats.packetLoss).formatted(.percent.precision(.fractionLength(1))),
                        isNumeric: true,
                        valueColor: lossHealth.tint
                    )
                }
                .adaptiveTransition(.opacity)
            }
            // System microphone modes only apply to voice processing input
            // Only Control Center can change them, the tile explains where
            if model.isVoiceProcessingActive {
                GridRow {
                    Button {
                        showsMicModeHint = true
                    } label: {
                        StatTile(label: L10n.Settings.micMode, value: micMode.title ?? "", accessory: "info.circle")
                    }
                    .buttonStyle(.surface)
                    .gridCellColumns(2)
                    .accessibilityHint(L10n.Settings.micModeFooter)
                    .popover(isPresented: $showsMicModeHint) {
                        Text(L10n.Settings.micModeFooter)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(idealWidth: 300)
                            .padding()
                            .presentationCompactAdaptation(.popover)
                    }
                }
                .adaptiveTransition(.opacity)
            }
        }
        .adaptiveAnimation(value: model.linkStats == nil)
        .trackingMicrophoneMode($micMode, while: model.isVoiceProcessingActive)
    }

    /// What the computer accepted once streaming, what was asked for before that
    private var format: String {
        guard let format = model.activeFormat ?? model.streamConfig?.requestedFormat else { return "" }
        return StreamText.format(format)
    }

    private var transport: String {
        guard let config = model.streamConfig else { return "" }
        return StreamText.transport(config.transport, fec: config.fecEnabled)
    }
}

private extension LinkHealth {
    /// Good links stay quiet in the primary text color; fair and poor call attention cleanly
    var tint: Color? {
        switch self {
        case .good: nil
        case .fair: .orange
        case .poor: .red
        }
    }
}

struct StatTile: View {
    let label: String
    let value: String
    /// Rolls the digits of values that update every second
    var isNumeric = false
    /// SF Symbol after the label for tiles that open something, such as a menu
    var accessory: String?
    /// Optional semantic tint for warning or poor link states
    var valueColor: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(label)
                if let accessory {
                    Spacer(minLength: 0)
                    Image(systemName: accessory)
                        .imageScale(.small)
                        .accessibilityHidden(true)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            // A placeholder keeps the tile height while the value is not known yet
            Text(value.isEmpty ? L10n.Status.waiting : value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(value.isEmpty ? AnyShapeStyle(.tertiary) : valueColor.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.primary))
                .contentTransition(isNumeric ? .numericText() : .opacity)
                .adaptiveAnimation(value: value)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.card, in: .rect(cornerRadius: SurfaceMetrics.tileRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
