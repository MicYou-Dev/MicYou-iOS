// SPDX-License-Identifier: GPL-3.0-or-later

import MicYouShared
import SwiftUI

/// Icon, name and version at the top of the page, long press copies the version
struct AboutHeader: View {
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize = 88

    private var version: String { L10n.About.versionValue(Diagnostics.version, build: Diagnostics.build) }

    var body: some View {
        VStack(spacing: 6) {
            AppIconView(size: iconSize)
                .padding(.bottom, 6)
            Text(L10n.App.name)
                .font(.title2.bold())
            Text(L10n.About.tagline(UIDevice.current.model))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text(version)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.fill.tertiary, in: Capsule())
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button(L10n.About.copy, systemImage: "doc.on.doc") {
                UIPasteboard.general.string = Diagnostics.appVersion
            }
        }
    }
}

/// A colored glyph tile like the ones in the Settings app
struct RowIcon: View {
    let systemImage: String
    let color: Color
    @ScaledMetric(relativeTo: .body) private var size = 30

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Icon tile with a title and an optional secondary line
struct RowLabel: View {
    let title: String
    var detail: String?
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: 14) {
            RowIcon(systemImage: systemImage, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }
}

/// Opens a page outside the app, marked with an arrow instead of a chevron
struct LinkRow: View {
    let title: String
    var detail: String?
    let systemImage: String
    let color: Color
    let url: URL

    var body: some View {
        Link(destination: url) {
            HStack {
                RowLabel(title: title, detail: detail, systemImage: systemImage, color: color)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isLink)
    }
}
