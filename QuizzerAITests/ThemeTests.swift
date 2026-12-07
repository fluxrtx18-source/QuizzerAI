import Testing
import UIKit
import SwiftUI
@testable import QuizzerAI

// MARK: - UIColor(rgb:) Tests

@Suite("UIColor(rgb:)")
struct UIColorRGBTests {

    // MARK: Pure primary colours (exact float boundary values)

    @Test("Pure red 0xFF0000 extracts r=1 g=0 b=0")
    func pureRed() {
        let color = UIColor(rgb: 0xFF0000)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: nil)
        #expect(r == 1.0)
        #expect(g == 0.0)
        #expect(b == 0.0)
    }

    @Test("Pure green 0x00FF00 extracts r=0 g=1 b=0")
    func pureGreen() {
        let color = UIColor(rgb: 0x00FF00)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: nil)
        #expect(r == 0.0)
        #expect(g == 1.0)
        #expect(b == 0.0)
    }

    @Test("Pure blue 0x0000FF extracts r=0 g=0 b=1")
    func pureBlue() {
        let color = UIColor(rgb: 0x0000FF)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: nil)
        #expect(r == 0.0)
        #expect(g == 0.0)
        #expect(b == 1.0)
    }

    @Test("White 0xFFFFFF extracts r=1 g=1 b=1")
    func white() {
        let color = UIColor(rgb: 0xFFFFFF)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: nil)
        #expect(r == 1.0)
        #expect(g == 1.0)
        #expect(b == 1.0)
    }

    @Test("Black 0x000000 extracts r=0 g=0 b=0")
    func black() {
        let color = UIColor(rgb: 0x000000)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: nil)
        #expect(r == 0.0)
        #expect(g == 0.0)
        #expect(b == 0.0)
    }

    // MARK: Alpha is always 1.0

    @Test("Alpha channel is always 1.0 (fully opaque)", arguments: [
        0x000000 as UInt32, 0xFF0000, 0xFFFFFF, 0x8552F2
    ])
    func alphaAlwaysOne(hex: UInt32) {
        let color = UIColor(rgb: hex)
        var a: CGFloat = 0
        color.getRed(nil, green: nil, blue: nil, alpha: &a)
        #expect(a == 1.0)
    }

    // MARK: Brand purple components (each channel independently)

    @Test("Brand purple 0x6E56FF has correct red channel")
    func brandPurpleRed() {
        let color = UIColor(rgb: 0x6E56FF)
        var r: CGFloat = 0
        color.getRed(&r, green: nil, blue: nil, alpha: nil)
        // 0x6E = 110; 110/255 ≈ 0.431
        #expect(abs(r - Double(110) / 255.0) < 0.001)
    }

    @Test("Brand purple 0x6E56FF has correct green channel")
    func brandPurpleGreen() {
        let color = UIColor(rgb: 0x6E56FF)
        var g: CGFloat = 0
        color.getRed(nil, green: &g, blue: nil, alpha: nil)
        // 0x56 = 86; 86/255 ≈ 0.337
        #expect(abs(g - Double(86) / 255.0) < 0.001)
    }

    @Test("Brand purple 0x6E56FF has correct blue channel")
    func brandPurpleBlue() {
        let color = UIColor(rgb: 0x6E56FF)
        var b: CGFloat = 0
        color.getRed(nil, green: nil, blue: &b, alpha: nil)
        // 0xFF = 255; 255/255 = 1.0
        #expect(b == 1.0)
    }
}

// MARK: - Color(hex:) smoke tests
//
// These only test that valid hex strings parse without asserting.
// The UIColor(rgb:) tests above verify the bit-extraction algorithm.

@Suite("Color(hex:)")
struct ColorHexTests {

    @Test("Hash-prefixed 6-digit hex parses without crashing")
    func hashPrefixedHex() {
        let _ = Color(hex: "#8552F2")
    }

    @Test("Bare 6-digit hex parses without crashing")
    func bareHex() {
        let _ = Color(hex: "8552F2")
    }

    @Test("Pure red #FF0000 produces correct red channel via UIColor bridge")
    func pureRedViaBridge() {
        let swiftUIColor = Color(hex: "#FF0000")
        let uiColor = UIColor(swiftUIColor)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: nil)
        #expect(abs(r - 1.0) < 0.01)
        #expect(abs(g - 0.0) < 0.01)
        #expect(abs(b - 0.0) < 0.01)
    }

    @Test("Pure blue #0000FF produces correct blue channel via UIColor bridge")
    func pureBluViaBridge() {
        let swiftUIColor = Color(hex: "#0000FF")
        let uiColor = UIColor(swiftUIColor)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: nil)
        #expect(abs(r - 0.0) < 0.01)
        #expect(abs(g - 0.0) < 0.01)
        #expect(abs(b - 1.0) < 0.01)
    }
}

// MARK: - AppearanceMode Tests

@Suite("AppearanceMode")
struct AppearanceModeTests {

    // MARK: Case inventory

    @Test("Has exactly three cases")
    func exactlyThreeCases() {
        #expect(AppearanceMode.allCases.count == 3)
    }

    @Test("Raw values are 0, 1, 2 matching system/light/dark order")
    func rawValues() {
        #expect(AppearanceMode.system.rawValue == 0)
        #expect(AppearanceMode.light.rawValue  == 1)
        #expect(AppearanceMode.dark.rawValue   == 2)
    }

    // MARK: label

    @Test("Label returns correct string for each mode", arguments: [
        (AppearanceMode.system, "Auto"),
        (.light, "Light"),
        (.dark,  "Dark"),
    ])
    func labelCorrect(mode: AppearanceMode, expected: String) {
        #expect(mode.label == expected)
    }

    // MARK: icon

    @Test("Icon is a non-empty SF Symbol name", arguments: AppearanceMode.allCases)
    func iconNonEmpty(mode: AppearanceMode) {
        #expect(!mode.icon.isEmpty)
    }

    @Test("Each mode has a distinct icon")
    func iconsAreDistinct() {
        let icons = AppearanceMode.allCases.map(\.icon)
        #expect(Set(icons).count == icons.count)
    }

    // MARK: colorScheme

    @Test("System mode colorScheme is nil (follows OS)")
    func systemColorSchemeIsNil() {
        #expect(AppearanceMode.system.colorScheme == nil)
    }

    @Test("Light mode maps to .light colorScheme")
    func lightColorScheme() {
        #expect(AppearanceMode.light.colorScheme == .light)
    }

    @Test("Dark mode maps to .dark colorScheme")
    func darkColorScheme() {
        #expect(AppearanceMode.dark.colorScheme == .dark)
    }

    @Test("Only system mode has nil colorScheme")
    func onlySystemIsNil() {
        let nonNilCount = AppearanceMode.allCases.filter { $0.colorScheme != nil }.count
        #expect(nonNilCount == 2)
    }

    // MARK: Round-trip via rawValue

    @Test("All modes survive rawValue round-trip", arguments: AppearanceMode.allCases)
    func rawValueRoundTrip(mode: AppearanceMode) throws {
        let recovered = try #require(AppearanceMode(rawValue: mode.rawValue))
        #expect(recovered == mode)
    }
}
