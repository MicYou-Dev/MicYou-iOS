// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouCore
import MicYouShared
import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presetTaps = 0
    @State private var restartTaps = 0

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 8) {
                        ForEach(StreamPreset.allCases) { preset in
                            PresetCard(preset: preset, isSelected: settings.matchingPreset == preset) {
                                presetTaps += 1
                                withAnimation(reduceMotion ? nil : Motion.state) { settings.apply(preset) }
                            }
                        }
                    }
                    .sensoryFeedback(.selection, trigger: presetTaps)
                    // Inset so the cards sit inside the section's rounded corners instead of being clipped by them
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                } header: {
                    Text(L10n.Settings.presets)
                }

                Section(L10n.Settings.connection) {
                    SegmentedRow(title: L10n.Settings.transport, selection: $settings.transport, hint: transportHint) {
                        ForEach(TransportMode.allCases) { Text($0.title).tag($0) }
                    }
                    // Disabled rather than removed, so switching presets does not make the list jump
                    Toggle(isOn: $settings.fecEnabled) {
                        Text(L10n.Settings.fec)
                        Text(settings.transport == .tcpUDP ? L10n.Settings.fecDetail : L10n.Settings.fecDetailTCP)
                    }
                    .disabled(settings.transport != .tcpUDP)
                    Toggle(L10n.Settings.autoReconnect, isOn: $settings.autoReconnect)
                    Toggle(isOn: $settings.autoConnect) {
                        Text(L10n.Settings.autoConnect)
                        Text(L10n.Settings.autoConnectDetail)
                    }
                }

                Section(L10n.Settings.audio) {
                    SegmentedRow(title: L10n.Settings.codec, selection: $settings.codec, hint: codecHint) {
                        ForEach(CodecChoice.allCases) { Text($0.title).tag($0) }
                    }
                    SegmentedRow(title: L10n.Settings.bitrate, selection: $settings.opusBitrate) {
                        ForEach(AppSettings.opusBitrates, id: \.self) { rate in
                            Text(L10n.Unit.kbps(rate / 1000)).tag(rate)
                        }
                    }
                    .disabled(settings.codec != .opus)
                    SegmentedRow(title: L10n.Settings.sampleRate, selection: $settings.sampleRate, hint: sampleRateHint) {
                        ForEach(AppSettings.sampleRates, id: \.self) { rate in
                            Text(L10n.Unit.kHz(rate)).tag(rate)
                        }
                    }
                    SegmentedRow(title: L10n.Settings.channels, selection: $settings.stereo, hint: channelsHint) {
                        Text(L10n.Common.mono).tag(false)
                        Text(L10n.Common.stereo).tag(true)
                    }
                    DataRateRow()
                }

                Section(L10n.Settings.microphone) {
                    InputPicker()
                    InputGainControl()
                    Toggle(isOn: $settings.voiceProcessing) {
                        Text(L10n.Settings.voiceProcessing)
                        Text(L10n.Settings.voiceProcessingDetail)
                    }
                    if settings.voiceProcessing {
                        MicrophoneModeRow()
                    }
                    if #available(iOS 26, *) {
                        HighQualityBluetoothRow()
                    }
                }

                Section(L10n.Settings.general) {
                    Toggle(isOn: Binding(get: { settings.pushToTalk }, set: { model.setPushToTalk($0) })) {
                        Text(L10n.Settings.pushToTalk)
                        Text(L10n.Settings.pushToTalkDetail)
                    }
                    Toggle(L10n.Settings.keepScreenOn, isOn: $settings.keepScreenOn)
                    Toggle(isOn: $settings.liveActivity) {
                        Text(L10n.Settings.liveActivity)
                        Text(L10n.Settings.liveActivityDetail)
                    }
                }

                Section {
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label(L10n.About.title, systemImage: "info.circle")
                    }
                }
            }
            // Pinned below the list rather than a section above it, so the rows do not move while being edited
            .safeAreaInset(edge: .bottom) {
                if model.hasPendingChanges {
                    PendingChangesBar {
                        restartTaps += 1
                        model.restart()
                        dismiss()
                    }
                    .adaptiveTransition(.bottomBar)
                }
            }
            .adaptiveAnimation(value: model.hasPendingChanges)
            .sensoryFeedback(.impact(weight: .medium), trigger: restartTaps)
            .navigationTitle(L10n.Common.settings)
            .navigationBarTitleDisplayMode(.inline)
            // Replaying the introduction from the about page needs the home screen
            .onChange(of: settings.welcomeShown) { _, shown in
                if !shown { dismiss() }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.done) { dismiss() }
                }
            }
        }
    }
}

extension SettingsView {
    private var transportHint: SettingHint {
        if model.selection == .usb {
            return SettingHint(text: L10n.Settings.transportUSBHint, systemImage: "cable.connector")
        }
        return switch settings.transport {
        case .tcpUDP: SettingHint(text: L10n.Settings.tcpUDPHint, systemImage: "bolt.fill")
        case .tcp: SettingHint(text: L10n.Settings.tcpOnlyHint, systemImage: "checkmark.shield.fill")
        }
    }

    private var codecHint: SettingHint {
        switch settings.codec {
        case .opus: SettingHint(text: L10n.Settings.opusHint, systemImage: "arrow.down.forward.and.arrow.up.backward")
        case .pcm: SettingHint(text: L10n.Settings.pcmHint, systemImage: "waveform")
        }
    }

    private var sampleRateHint: SettingHint? {
        guard settings.codec == .opus, settings.sampleRate == 44100 else { return nil }
        return SettingHint(text: L10n.Settings.opusNo44, systemImage: "info.circle")
    }

    /// The voice chat mode offers no stereo polar pattern, capture duplicates mono instead
    private var channelsHint: SettingHint? {
        guard settings.stereo, settings.voiceProcessing else { return nil }
        return SettingHint(
            text: L10n.Settings.stereoVoiceProcessing,
            systemImage: "exclamationmark.triangle.fill",
            style: .warning,
            action: (L10n.Settings.turnOffVoiceProcessing, { settings.voiceProcessing = false })
        )
    }
}
