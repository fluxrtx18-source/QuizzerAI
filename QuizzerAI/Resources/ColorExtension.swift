import SwiftUI

// MARK: - Hex color init

extension Color {
    /// Init from a hex string like "#8552F2" or "8552F2"
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        let scanned = Scanner(string: cleaned).scanHexInt64(&value)
        #if DEBUG
        assert(scanned && cleaned.count == 6,
               "Color(hex:) received invalid hex string: '\(hex)'")
        #endif

        guard scanned, cleaned.count == 6 else {
            // Release fallback: neutral ocean teal instead of invisible black
            self.init(red: 0.08, green: 0.52, blue: 0.48)
            return
        }

        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8)  & 0xFF) / 255
        let b = Double(value          & 0xFF) / 255

        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - Adaptive semantic colors
//
// All values switch between light and dark appearances automatically via
// UIColor(dynamicProvider:). Use these instead of hard-coded Color(hex:)
// so every surface looks correct on both white and black backgrounds.

enum AppColor {

    // MARK: Text

    /// High-contrast body text. Near-black on white; near-white on black.
    static let textPrimary   = Color(UIColor.adaptive(light: 0x111111, dark: 0xF0F0F0))

    /// Mid-gray — subtitles, deck names, secondary information.
    static let textSecondary = Color(UIColor.adaptive(light: 0x999999, dark: 0x9A9A9A))

    /// Slightly lighter mid-gray — used in paywall / timeline body copy.
    static let textMuted     = Color(UIColor.adaptive(light: 0x888888, dark: 0x9A9A9A))

    /// Light gray — timestamps, footers, helper hints.
    static let textTertiary  = Color(UIColor.adaptive(light: 0xBBBBBB, dark: 0x777777))

    /// Section-header uppercase label.
    static let sectionTitle  = Color(UIColor.adaptive(light: 0xAAAAAA, dark: 0x666666))

    // MARK: Chrome

    /// Disclosure chevron / right-arrow indicator.
    static let chevron       = Color(UIColor.adaptive(light: 0xCCCCCC, dark: 0x555555))

    /// Hairline separators between rows and in stats strip.
    static let separator     = Color(UIColor.adaptive(light: 0xE8E8E8, dark: 0x2A2A35))

    // MARK: Brand accent (theme-aware)

    /// Interactive accent — buttons, selected borders, icon fills. Resolves from the
    /// user's selected `AppTheme` AND the current light/dark appearance.
    static let brand: Color = Color(UIColor { trait in
        let dark = trait.userInterfaceStyle == .dark
        let theme = AppTheme.current
        return UIColor(rgb: dark ? theme.darkBrand : theme.lightBrand)
    })

    /// Secondary accent / gradient end-stop of the selected theme.
    static let brandEnd: Color = Color(UIColor { trait in
        let dark = trait.userInterfaceStyle == .dark
        let theme = AppTheme.current
        return UIColor(rgb: dark ? theme.darkEnd : theme.lightEnd)
    })

    /// Legible foreground for content drawn ON `brand` (button labels, icons).
    static let onBrand: Color = Color(UIColor { trait in
        let dark = trait.userInterfaceStyle == .dark
        let theme = AppTheme.current
        return UIColor(rgb: dark ? theme.darkOnBrand : theme.lightOnBrand)
    })

    /// Specular rim for Liquid Glass surfaces.
    static let glassStroke = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.22)
            : UIColor.white.withAlphaComponent(0.9)
    })

    // MARK: Semantic status colors

    /// Positive confirmation — goal met, "Got it", bonus scans.
    static let success     = Color(UIColor.systemGreen)

    /// Caution / attention — low scans, streak flame, model warming up.
    static let warning     = Color(UIColor.systemOrange)

    /// Destructive / error — discard, zero scans left, "Again".
    static let destructive = Color(UIColor.systemRed)
}

// MARK: - Accent themes

/// User-selectable accent theme layered on top of the Pure Liquid Glass base.
enum AppTheme: Int, CaseIterable, Identifiable {
    case pureGlass   = 0
    case solarAmber  = 1
    case deepOcean   = 2
    case signalLime  = 3

    var id: Int { rawValue }

    /// Currently selected theme, read straight from UserDefaults so dynamic
    /// UIColor providers can resolve it without SwiftUI environment access.
    static var current: AppTheme {
        AppTheme(rawValue: UserDefaults.standard.integer(forKey: UserDefaultsKeys.accentTheme)) ?? .pureGlass
    }

    var label: String {
        switch self {
        case .pureGlass:  "Pure Glass"
        case .solarAmber: "Solar Amber"
        case .deepOcean:  "Deep Ocean"
        case .signalLime: "Signal Lime"
        }
    }

    var icon: String {
        switch self {
        case .pureGlass:  "sparkles"
        case .solarAmber: "sun.max.circle.fill"
        case .deepOcean:  "water.waves"
        case .signalLime: "bolt.circle.fill"
        }
    }

    var lightBrand: UInt32 {
        switch self {
        case .pureGlass:  0x111318
        case .solarAmber: 0xD97706
        case .deepOcean:  0x0D9488
        case .signalLime: 0x15803D
        }
    }
    var darkBrand: UInt32 {
        switch self {
        case .pureGlass:  0xF5F5F7
        case .solarAmber: 0xF59E0B
        case .deepOcean:  0x14B8A6
        case .signalLime: 0xA3E635
        }
    }
    var lightEnd: UInt32 {
        switch self {
        case .pureGlass:  0x334155
        case .solarAmber: 0xEA580C
        case .deepOcean:  0x0284C7
        case .signalLime: 0x22C55E
        }
    }
    var darkEnd: UInt32 {
        switch self {
        case .pureGlass:  0xCBD5E1
        case .solarAmber: 0xEA580C
        case .deepOcean:  0x0284C7
        case .signalLime: 0x22C55E
        }
    }
    var lightOnBrand: UInt32 { 0xFFFFFF }
    var darkOnBrand: UInt32 {
        switch self {
        case .pureGlass:  0x0B0C10
        case .solarAmber: 0x1C1917
        case .deepOcean:  0x042F2E
        case .signalLime: 0x0B0C0E
        }
    }

    /// Hex of the swatch dot shown in the theme picker.
    var swatchHex: String {
        switch self {
        case .pureGlass:  "#F5F5F7"
        case .solarAmber: "#F59E0B"
        case .deepOcean:  "#14B8A6"
        case .signalLime: "#A3E635"
        }
    }
}

// MARK: - Liquid Glass surface

extension View {
    /// Pure iOS 26 Liquid Glass card: translucent material + specular rim.
    func liquidGlassCard(cornerRadius: CGFloat = 22) -> some View {
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(AppColor.glassStroke, lineWidth: 1)
            )
    }
}

// MARK: - UIColor dynamic helpers

extension UIColor {
    /// Returns a dynamic color that resolves `lightHex` in light mode and
    /// `darkHex` in dark mode. Both values are 24-bit RGB (`0xRRGGBB`).
    static func adaptive(light lightHex: UInt32, dark darkHex: UInt32) -> UIColor {
        UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(rgb: darkHex)
                : UIColor(rgb: lightHex)
        }
    }

    convenience init(rgb hex: UInt32) {
        self.init(
            red:   CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >>  8) & 0xFF) / 255,
            blue:  CGFloat( hex        & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - Appearance mode

/// User-selectable colour scheme preference stored in UserDefaults.
enum AppearanceMode: Int, CaseIterable {
    case system = 0
    case light  = 1
    case dark   = 2

    var label: String {
        switch self {
        case .system: "Auto"
        case .light:  "Light"
        case .dark:   "Dark"
        }
    }

    var icon: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light:  "sun.max.fill"
        case .dark:   "moon.fill"
        }
    }

    /// Maps to SwiftUI's `ColorScheme`. `nil` means follow system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light:  .light
        case .dark:   .dark
        }
    }
}
