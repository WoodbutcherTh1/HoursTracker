import SwiftUI

/// The one dark background color the whole app paints on, and the only place it is
/// defined. Home, History, Export, Settings, the payslip library and detail screens,
/// the guide, the theme picker, the lock screen and the launch splash all read this
/// token, so changing it in the picker changes every screen at once rather than only
/// the chrome behind the tab bar.
///
/// Same shape as `HomeAccentTheme`: a `@Published` color mirrored into `UserDefaults`
/// as hex, a curated preset list, and a `reset()` back to the shipped default. As of
/// the 2026 theme refresh the shipped default is Onyx (pure black); anyone who
/// already picked a background keeps it — this only changes what a fresh install
/// starts with.
///
/// Every preset is deliberately darker than `HomeNeon.card` in all three channels, so
/// cards, sheets, and rows keep reading as lifted *above* the background whichever one
/// is chosen — including pure-black Onyx.
@MainActor
final class AppBackgroundTheme: ObservableObject {
    static let shared = AppBackgroundTheme()

    private static let storageKey = "appBackgroundColorHex"
    /// Onyx — pure black, the shipped default as of the 2026 theme refresh.
    static let defaultHex = DS.Design2027.isOn ? "0F1317" : "000000"

    @Published var background: Color {
        didSet {
            UserDefaults.standard.set(background.hexString, forKey: Self.storageKey)
        }
    }

    private init(defaults: UserDefaults = .standard) {
        let hex = defaults.string(forKey: Self.storageKey) ?? Self.defaultHex
        background = Color(hex: hex)
    }

    func reset() {
        background = Color(hex: Self.defaultHex)
    }

    /// Plain-language names rather than evocative ones: this list is read while choosing,
    /// and "Midnight" tells you what you are about to get in a way "Raven" does not.
    static let presets: [(name: String, hex: String)] = [
        ("Midnight", "0A0D0F"),
        ("Charcoal", "121618"),
        ("Graphite", "131313"),
        ("Slate", "0D141C"),
        ("Onyx", "000000"),
        ("Lifted", "0F1317")
    ]

    /// Localized preset name — falls back to the English name for anything unrecognized
    /// (e.g. a hex the user picked by hand).
    static func localizedPresetName(_ name: String) -> String {
        switch name {
        case "Midnight": return L10n.homeBackgroundMidnight
        case "Charcoal": return L10n.homeBackgroundCharcoal
        case "Graphite": return L10n.homeBackgroundGraphite
        case "Slate": return L10n.homeBackgroundSlate
        case "Onyx": return L10n.homeBackgroundOnyx
        case "Lifted": return "Lifted"
        default: return name
        }
    }
}
