import SwiftUI

/// "Calm Neon" design tokens — the one place colors, type, spacing, radii,
/// elevation and motion are defined (approved design system, Step 2).
///
/// Surfaces stay dark; depth comes from surface lightness + a hairline, not
/// shadows. One static glow per screen, behind the hero element only.
/// Contrast ratios in the comments are WCAG, against `bg.card` (#16191D).
enum DS {
    // MARK: 2027 design test

    /// One switch for the 2027 look (lifted dark surfaces, softer glow, pill tab
    /// bar, clock-out confirmation, break card). Read once per launch so every
    /// screen agrees. Default is ON on this test branch. To compare with the old
    /// look without touching code, add `-design2027 NO` to the Xcode scheme's
    /// "Arguments Passed On Launch" (or `defaults write … design2027 -bool NO`).
    enum Design2027 {
        static let key = "design2027"
        /// `bool(forKey:)`, not `as? Bool`: a launch argument arrives as the string
        /// "NO", which the cast rejects — the flag then stayed ON.
        static let isOn: Bool = UserDefaults.standard.object(forKey: key) == nil
            || UserDefaults.standard.bool(forKey: key)
    }

    // MARK: Colors

    enum Palette {
        // Surfaces. `bg.base` is the user's chosen background (AppBackgroundTheme),
        // default #0A0D0F.
        static let card = Color(hex: Design2027.isOn ? "171B20" : "16191D")
        static let raised = Color(hex: Design2027.isOn ? "20252B" : "1E2227")
        static let hairline = Color.white.opacity(0.08)

        // Text
        static let textPrimary = Color(hex: "F2F4F5")    // 16.0:1
        static let textSecondary = Color(hex: "A3ABB2")  // 7.6:1
        static let textTertiary = Color(hex: "7C858D")   // 4.7:1 — metadata only
        /// Text on an accent-filled button (≥ 5:1 on every accent preset).
        static let ink = Color(hex: "06110B")

        // States (fixed — they carry meaning, never follow the accent)
        static let clockedIn = Color(hex: "FF6B6B")      // 6.4:1
        static let onBreak = Color(hex: "FFB547")        // 10.0:1
        static let overdue = Color(hex: "FF453A")        // 5.2:1
        static let success = Color(hex: "34D399")        // 9.2:1
        static let warning = Color(hex: "FBBF24")        // 10.6:1
        static let info = Color(hex: "60A5FA")           // 6.9:1

        // Pay tiers — warmer = more per hour
        static let ot125 = Color(hex: "F5B942")          // 10.0:1
        static let ot150 = Color(hex: "FF8A4C")          // 7.6:1
    }

    // MARK: Spacing (base 4)

    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 48
    }

    // MARK: Corner radius (always .continuous)

    enum Radius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    // MARK: Motion

    enum Motion {
        static let press = Animation.easeOut(duration: 0.15)
        static let state = Animation.spring(response: 0.3, dampingFraction: 0.85)
        static let screen = Animation.spring(response: 0.4, dampingFraction: 0.9)
        /// What every movement collapses to under Reduce Motion.
        static let reduced = Animation.easeInOut(duration: 0.2)

        static func animation(_ base: Animation, reduceMotion: Bool) -> Animation {
            reduceMotion ? reduced : base
        }
    }
}

// MARK: - Typography

/// Type scale. Everything scales with Dynamic Type. Numbers use SF Pro Rounded
/// with monospaced digits and are forced left-to-right so they never reorder or
/// crowd inside Hebrew/Arabic layouts. Floors: 14pt content, 12pt metadata,
/// never below 11pt.
enum DSText {
    case numHero, numLarge, statMono
    case titleScreen, titleSection, sectionHeader, headline, body, callout, sub, meta, caption

    fileprivate var spec: (size: CGFloat, style: Font.TextStyle, weight: Font.Weight, rounded: Bool) {
        switch self {
        case .numHero: return (48, .largeTitle, .bold, true)
        case .numLarge: return (28, .title, .semibold, true)
        // Inline stat/number value (e.g. a row's trailing figure) — monospaced
        // *design*, not just monospaced digits, per the premium numeric scale.
        case .statMono: return (17, .body, .bold, false)
        // Rounded design on top of the premium look; the "AI-rushed" flatness this
        // replaces was every screen title sharing the system body typeface.
        case .titleScreen: return (28, .title, .bold, true)
        case .titleSection: return (20, .title3, .semibold, false)
        // All-caps, letter-spaced eyebrow label above a group of content.
        // `.tracking` is applied in `dsFont` below since it isn't part of `Font`.
        case .sectionHeader: return (12, .footnote, .bold, true)
        case .headline: return (17, .headline, .semibold, false)
        case .body: return (17, .body, .regular, false)
        case .callout: return (16, .callout, .regular, false)
        case .sub: return (14, .subheadline, .regular, false)
        case .meta: return (12, .footnote, .regular, false)
        case .caption: return (11, .caption2, .regular, false)
        }
    }

    var isNumber: Bool { self == .numHero || self == .numLarge }
}

extension View {
    /// Applies a type-scale token. `weight` overrides the token's default weight
    /// (e.g. a Semibold `.sub` label).
    @ViewBuilder
    func dsFont(_ token: DSText, weight: Font.Weight? = nil) -> some View {
        let spec = token.spec
        if token.isNumber {
            self.htFont(size: spec.size, relativeTo: spec.style, weight: weight ?? spec.weight, design: .rounded)
                .monospacedDigit()
                .environment(\.layoutDirection, .leftToRight)
        } else if token == .statMono {
            self.htFont(size: spec.size, relativeTo: spec.style, weight: weight ?? spec.weight, design: .monospaced)
        } else if token == .sectionHeader {
            self.htFont(size: spec.size, relativeTo: spec.style, weight: weight ?? spec.weight, design: .rounded)
                .tracking(0.5)
                .textCase(.uppercase)
        } else if token == .titleScreen {
            self.htFont(size: spec.size, relativeTo: spec.style, weight: weight ?? spec.weight, design: .rounded)
        } else if token == .body {
            self.htFont(size: spec.size, relativeTo: spec.style, weight: weight ?? spec.weight)
                .lineSpacing(4)
        } else {
            self.htFont(size: spec.size, relativeTo: spec.style, weight: weight ?? spec.weight)
        }
    }

    /// `elev.1`: card surface + hairline.
    func dsCard(radius: CGFloat = DS.Radius.lg, fill: Color = DS.Palette.card) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(DS.Palette.hairline, lineWidth: 1)
                )
        )
    }
}

// MARK: - Components

/// Primary CTA: accent fill, ink text, 56pt capsule. Press = scale 0.97 + the
/// accent glow (`elev.glow`) while held.
struct DSPrimaryButtonStyle: ButtonStyle {
    var accent: Color
    var isEnabled = true
    /// Overrides the flat `accent` fill when set. HARDCODED FIX: Onboarding's primary
    /// CTA ships the literal brand cyan→green gradient instead of a single flat
    /// color — a solid fill of the default Neon Cyan accent was being seen/reported
    /// as plain system blue, so the two-color gradient makes the brand identity
    /// unambiguous regardless of how a single hue reads on a given screen.
    var gradient: LinearGradient?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dsFont(.headline)
            .foregroundStyle(DS.Palette.ink.opacity(isEnabled ? 1 : 0.5))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 56)
            .background(
                Capsule(style: .continuous)
                    .fill(gradient.map { AnyShapeStyle($0) } ?? AnyShapeStyle(accent))
                    .opacity(isEnabled ? 1 : 0.35)
            )
            .shadow(color: configuration.isPressed && isEnabled ? accent.opacity(0.25) : .clear, radius: 16)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(DS.Motion.press, value: configuration.isPressed)
    }
}

/// The single static glow of a screen: a soft radial accent wash behind the hero.
struct DSHeroGlow: View {
    var color: Color

    var body: some View {
        RadialGradient(
            colors: [color.opacity(0.10), color.opacity(0)],
            center: .center,
            startRadius: 0,
            endRadius: 160
        )
        .frame(width: 320, height: 320)
        // Sits behind the door/live card on every Home redraw; flattening it
        // to one GPU-composited layer avoids re-rasterizing the gradient on
        // every frame those views animate.
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
