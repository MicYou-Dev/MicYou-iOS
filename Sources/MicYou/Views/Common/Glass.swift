// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// Shared corner radii so cards and tiles stay visually consistent across screens
enum SurfaceMetrics {
    static let cardRadius: CGFloat = 22
    static let tileRadius: CGFloat = 16
    static let floatingBarRadius: CGFloat = 26
}

extension ShapeStyle where Self == Color {
    /// Raised surface on the grouped background, the same as a form row
    static var card: Color { Color(.secondarySystemGroupedBackground) }
}

extension View {
    /// Liquid Glass on iOS 26, a bordered button before
    @ViewBuilder
    func glassButtonStyle() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }

    /// Tinted Liquid Glass on iOS 26, a filled button before
    @ViewBuilder
    func glassProminentButtonStyle() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    /// Floating Liquid Glass action bar on iOS 26, edge-to-edge system bar before
    func floatingActionBar(maxWidth: CGFloat? = nil) -> some View {
        modifier(FloatingActionBar(maxWidth: maxWidth))
    }
}

extension View {
    /// Liquid Glass on iOS 26, tinted when given a color, interactive for tappable surfaces
    /// Before iOS 26 the tint or the fallback fills the shape instead
    /// Keeps one view for every state so tint changes animate rather than swap views
    func glassSurface(
        in shape: some Shape,
        tint: Color? = nil,
        interactive: Bool = true,
        fallback: some ShapeStyle = .card
    ) -> some View {
        modifier(GlassSurface(shape: shape, tint: tint, interactive: interactive, fallback: AnyShapeStyle(fallback)))
    }
}

private struct FloatingActionBar: ViewModifier {
    let maxWidth: CGFloat?

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: maxWidth ?? .infinity)
                .glassEffect(.regular, in: .rect(cornerRadius: SurfaceMetrics.floatingBarRadius, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
        } else {
            content
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: maxWidth ?? .infinity)
                .frame(maxWidth: .infinity)
                .background(.bar)
        }
    }
}

private struct GlassSurface<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    let fallback: AnyShapeStyle

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            content.background(tint.map { AnyShapeStyle($0) } ?? fallback, in: shape)
        }
    }
}
