// SPDX-License-Identifier: GPL-3.0-or-later

import AVFoundation
import MicYouCore
import MicYouShared
import SwiftUI

/// Shown once a setting differs from the running stream, which keeps its settings until it reconnects
struct PendingChangesBar: View {
    let restart: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(L10n.Settings.appliesNextTime)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action: restart) {
                Label(L10n.Settings.reconnectToApply, systemImage: "arrow.clockwise")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .glassProminentButtonStyle()
            .controlSize(.large)
            .buttonBorderShape(.capsule)
        }
        .floatingActionBar()
    }
}

/// Roughly how much the stream sends with the current choices
struct DataRateRow: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let kbps = settings.streamOptions.estimatedBitrate / 1000
        LabeledContent(L10n.Settings.dataRate) {
            Text(L10n.Settings.dataRateValue(L10n.Unit.kbps(kbps)))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(kbps)))
        }
        .adaptiveAnimation(value: kbps)
    }
}

/// The microphone to record from, switches right away while streaming
struct InputPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Picker(selection: Binding(get: { settings.input }, set: { model.setInput($0) })) {
            ForEach(model.inputChoices) { option in
                Label(option.name, systemImage: option.symbol)
                    .tag(option.preference)
            }
        } label: {
            Text(L10n.Settings.input)
        }
        .task { model.refreshInputOptions() }
    }
}

/// Full bandwidth AirPods recording, which only the default mode offers, applies right away
struct HighQualityBluetoothRow: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { settings.highQualityBluetooth }, set: { model.setHighQualityBluetooth($0) })) {
                Text(L10n.Settings.highQualityBluetooth)
                Text(L10n.Settings.highQualityBluetoothDetail)
            }
            if settings.highQualityBluetooth && settings.voiceProcessing {
                SettingHint(
                    text: L10n.Settings.highQualityBluetoothVoiceProcessing,
                    systemImage: "exclamationmark.triangle.fill",
                    style: .warning,
                    action: (L10n.Settings.turnOffVoiceProcessing, { settings.voiceProcessing = false })
                )
                .adaptiveTransition(.opacity)
            }
        }
        .adaptiveAnimation(value: settings.highQualityBluetooth && settings.voiceProcessing)
    }
}

/// The system microphone mode, such as Voice Isolation, which only the user can change in Control Center
/// It only applies to voice processing input, so the mode is shown while such a stream runs
struct MicrophoneModeRow: View {
    @Environment(AppModel.self) private var model
    @State private var mode = AVCaptureDevice.activeMicrophoneMode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(L10n.Settings.micMode, value: model.isVoiceProcessingActive ? mode.title ?? "" : "")
            SettingHint(text: L10n.Settings.micModeFooter, systemImage: "switch.2")
        }
        .trackingMicrophoneMode($mode, while: model.isVoiceProcessingActive)
    }
}

/// A label above a full width segmented control, so every choice is visible without opening a menu, and a hint below it
struct SegmentedRow<Value: Hashable, Options: View>: View {
    let title: String
    @Binding var selection: Value
    /// Explains the current choice or warns about it
    var hint: SettingHint?
    @ViewBuilder var options: Options

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
            Picker(title, selection: $selection) {
                options
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if let hint {
                // Replaced as a whole, so the old text fades out instead of morphing into the new one
                hint
                    .id(hint.text)
                    .adaptiveTransition(.opacity)
            }
        }
        .padding(.vertical, 4)
        .adaptiveAnimation(value: hint?.text)
    }
}

/// One of the presets at the top of the settings, outlined when the current settings match it
struct PresetCard: View {
    let preset: StreamPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Text(preset.title)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(preset.transport.title)
                    Text(codec)
                }
                .font(.caption)
                .opacity(0.75)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .glassSurface(in: Self.shape, tint: isSelected ? .accentColor : nil, fallback: .fill.tertiary)
            .contentShape(Self.shape)
        }
        .buttonStyle(.surface)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Concentric with the section around it, which the row insets by 8 points
    private static let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    private var codec: String {
        let detail = preset.codec == .opus ? L10n.Unit.kbps(preset.opusBitrate / 1000) : L10n.Unit.kHz(preset.sampleRate)
        return L10n.Common.codecAndRate(preset.codec.shortName, detail)
    }
}
