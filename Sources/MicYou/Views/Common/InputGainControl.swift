// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouShared
import SwiftUI

/// Software gain slider, applies immediately, shared with the settings screen
struct InputGainControl: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canReset: Bool {
        settings.inputGainDB != AppSettings.defaultInputGainDB
    }

    /// Subtle haptic landmarks at the ends and the default gain without buzzing on every 1 dB step
    private var gainDetent: Double? {
        let value = settings.inputGainDB
        let range = AppSettings.inputGainRange
        if value == range.lowerBound || value == AppSettings.defaultInputGainDB || value == range.upperBound {
            return value
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(L10n.Settings.inputGain) {
                HStack(spacing: 10) {
                    if canReset {
                        Button(L10n.Settings.resetInputGain) {
                            withAnimation(reduceMotion ? nil : Motion.state) {
                                model.setInputGain(AppSettings.defaultInputGainDB)
                            }
                        }
                        .font(.caption.weight(.medium))
                        .buttonStyle(.borderless)
                        .adaptiveTransition(.opacity)
                    }
                    Text(L10n.Unit.signedDB(settings.inputGainDB))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: settings.inputGainDB))
                        .adaptiveAnimation(Motion.quick, value: settings.inputGainDB)
                }
                .adaptiveAnimation(value: canReset)
            }
            Slider(
                value: Binding(get: { settings.inputGainDB }, set: { model.setInputGain($0.rounded()) }),
                in: AppSettings.inputGainRange,
                step: 1
            ) {
                Text(L10n.Settings.inputGain)
            } minimumValueLabel: {
                Image(systemName: "speaker.wave.1")
            } maximumValueLabel: {
                Image(systemName: "speaker.wave.3")
            }
            .foregroundStyle(.secondary)
        }
        .sensoryFeedback(.selection, trigger: gainDetent) { old, new in
            new != nil && new != old
        }
    }
}
