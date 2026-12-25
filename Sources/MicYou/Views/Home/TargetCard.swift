// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouShared
import SwiftUI

/// Shows where the next stream goes, tapping it opens the picker
struct TargetCard: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(.fill.tertiary, in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.Home.targetLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                    if let subtitle {
                        HStack(spacing: 6) {
                            if let indicatorColor = availabilityColor {
                                Circle()
                                    .fill(indicatorColor)
                                    .frame(width: 6, height: 6)
                                    .accessibilityHidden(true)
                            }
                            Text(subtitle)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                HStack(spacing: 2) {
                    Text(L10n.Home.change)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(in: .rect(cornerRadius: SurfaceMetrics.cardRadius, style: .continuous))
            .contentShape(.rect(cornerRadius: SurfaceMetrics.cardRadius))
            // Bonjour results arrive outside any transaction, fade the line instead of snapping
            .contentTransition(.opacity)
            .adaptiveAnimation(value: subtitle)
            .adaptiveAnimation(value: title)
        }
        .buttonStyle(.surface)
        .keyboardShortcut("k", modifiers: .command)
        // Long press switches between nearby and recent computers without opening the picker
        .contextMenu { quickSwitch }
        .sensoryFeedback(.selection, trigger: model.selection)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.canConnect ? L10n.Status.ready(title) : title)
        .accessibilityValue(subtitle ?? "")
        .accessibilityHint(L10n.Home.chooseComputer)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var quickSwitch: some View {
        if !model.browser.servers.isEmpty {
            Section(L10n.Home.nearbyHeader) {
                ForEach(model.browser.servers) { server in
                    Toggle(isOn: Binding(
                        get: { model.selection == .discovered(name: server.name) },
                        set: { _ in model.selection = .discovered(name: server.name) }
                    )) {
                        Label(server.displayName, systemImage: "desktopcomputer")
                    }
                }
            }
        }
        if !settings.recentHosts.isEmpty {
            Section(L10n.Home.recentAddresses) {
                ForEach(settings.recentHosts, id: \.self) { host in
                    Toggle(isOn: Binding(
                        get: { model.selection == .manual && settings.matchesRecentHost(host) },
                        set: { _ in
                            settings.applyRecentHost(host)
                            model.selection = .manual
                        }
                    )) {
                        Label(host, systemImage: "network")
                    }
                }
            }
        }
        Toggle(isOn: Binding(get: { model.selection == .usb }, set: { _ in model.selection = .usb })) {
            Label(L10n.Home.usbName, systemImage: "cable.connector")
        }
        Button(L10n.Home.chooseComputer, systemImage: "ellipsis.circle", action: action)
    }

    private var symbol: String {
        switch model.selection {
        case .discovered: "desktopcomputer"
        case .manual: "network"
        case .usb: "cable.connector"
        }
    }

    private var title: String {
        model.selectedName ?? L10n.Home.noTarget
    }

    private var availabilityColor: Color? {
        guard case .discovered(let name) = model.selection else { return nil }
        return model.browser.servers.contains { $0.name == name } ? .green : Color(.tertiaryLabel)
    }

    private var subtitle: String? {
        switch model.selection {
        case .discovered(let name):
            return model.browser.servers.contains { $0.name == name } ? L10n.Home.nearbyHeader : L10n.Home.searching
        case .manual:
            guard let target = settings.manualTarget else { return nil }
            return L10n.Common.joined([L10n.Home.manualHeader, "\(L10n.Home.port) \(target.port)"])
        case .usb:
            return L10n.Home.usbSubtitle
        }
    }
}
