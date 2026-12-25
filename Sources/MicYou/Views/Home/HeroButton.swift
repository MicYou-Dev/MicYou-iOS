// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The large round button in the middle of the idle screen
struct HeroButton: View {
    let title: String
    /// Short directional cue inside the button, such as "Tap to Start"
    var cue: String?
    var cueSymbol: String = "hand.tap.fill"
    let systemImage: String
    /// Tinted when it connects, plain glass when it only opens the picker
    let isProminent: Bool
    let action: () -> Void
    /// Grows with Dynamic Type so the title keeps room, capped to stay on screen
    @ScaledMetric(relativeTo: .title3) private var diameter: CGFloat = 196

    private var size: CGFloat { min(diameter, 268) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 44, weight: .semibold))
                    .contentTransition(.magicReplace)
                Text(title)
                    .contentTransition(.opacity)
                    .font(.title2.weight(.bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
                if let cue {
                    HStack(spacing: 4) {
                        Image(systemName: cueSymbol)
                            .font(.caption2.weight(.bold))
                        Text(cue)
                            .font(.caption.weight(.semibold))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        isProminent ? Color.white.opacity(0.22) : Color.primary.opacity(0.08),
                        in: .capsule
                    )
                    .padding(.top, 2)
                    .adaptiveTransition(.opacity)
                }
            }
            .padding(20)
            .frame(width: size, height: size)
            .foregroundStyle(isProminent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .glassSurface(in: .circle, tint: isProminent ? .accentColor : nil)
            .overlay {
                // Crisp outer ring reinforces the circular tap target
                Circle()
                    .strokeBorder(
                        isProminent ? Color.white.opacity(0.28) : Color.primary.opacity(0.1),
                        lineWidth: 1.5
                    )
            }
            .contentShape(.circle)
            .adaptiveAnimation(value: isProminent)
        }
        .buttonStyle(.surface)
        .background {
            if isProminent {
                BeaconHalo(size: size)
                    .adaptiveTransition(.opacity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(cue ?? "")
        .accessibilityAddTraits(.isButton)
    }
}

/// Layered radial glow behind the primary connect button that breathes gently without offscreen blur passes
private struct BeaconHalo: View {
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var glow = false

    private var shouldAnimate: Bool {
        scenePhase == .active && !reduceMotion
    }

    var body: some View {
        ZStack {
            // Wide radial aura that breathes softly outward
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.accentColor.opacity(0.46),
                            Color.accentColor.opacity(0.16),
                            Color.accentColor.opacity(0),
                        ],
                        center: .center,
                        startRadius: size * 0.28,
                        endRadius: size * 0.82
                    )
                )
                .frame(width: size * 1.65, height: size * 1.65)
                .scaleEffect(glow ? 1.07 : 0.94)
                .opacity(glow ? 1 : 0.68)

            // Tighter inner bloom drawn as a pure gradient instead of an offscreen Gaussian blur
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.accentColor.opacity(glow ? 0.52 : 0.34),
                            Color.accentColor.opacity(glow ? 0.24 : 0.14),
                            Color.accentColor.opacity(0),
                        ],
                        center: .center,
                        startRadius: size * 0.36,
                        endRadius: size * 0.66
                    )
                )
                .frame(width: size * 1.32, height: size * 1.32)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: shouldAnimate, initial: true) { _, active in
            if active {
                withAnimation(Motion.halo.repeatForever(autoreverses: true)) {
                    glow = true
                }
            } else {
                withAnimation(reduceMotion ? nil : Motion.exit) {
                    glow = false
                }
            }
        }
    }
}
