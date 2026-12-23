import AppKit
import SwiftUI

/// One opaque color with a Light and a Dark value. SwiftUI and the contrast tests resolve the same `NSColor`.
struct ThemeColor: ShapeStyle {
    let nsColor: NSColor

    /// sRGB, as `0xRRGGBB`. The provider is not actor-isolated, because SwiftUI can resolve it off the main thread.
    init(light: UInt32, dark: UInt32) {
        nsColor = NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
    }

    var color: Color {
        Color(nsColor: nsColor)
    }

    func resolve(in _: EnvironmentValues) -> Color {
        color
    }
}

/// Text and accent tokens meet WCAG AA (4.5:1) on every surface. Accents meet 3:1 on `track`.
/// The accents have a uniform OKLCH lightness: 0.48 in Light and 0.80 in Dark.
enum Theme {
    static let canvas = ThemeColor(light: 0xF5F5F7, dark: 0x1C1C1E)
    static let card = ThemeColor(light: 0xFFFFFF, dark: 0x28282B)
    static let selected = ThemeColor(light: 0xE8F0FC, dark: 0x22344D)
    /// Empty part of a bar. Not a text surface.
    static let track = ThemeColor(light: 0xD9D9DE, dark: 0x48484C)
    /// Decorative hairlines.
    static let line = ThemeColor(light: 0xDCDCE0, dark: 0x3A3A3E)

    static let textPrimary = ThemeColor(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let textSecondary = ThemeColor(light: 0x56565B, dark: 0xB4B4BA)

    /// CPU and performance cores. `oklch(0.48 0.150 255)` / `oklch(0.80 0.102 255)`
    static let cpu = ThemeColor(light: 0x0E5CAF, dark: 0x91C1FF)
    /// Memory, efficiency cores and normal pressure. `oklch(0.48 0.132 150)` / `oklch(0.80 0.130 150)`
    static let memory = ThemeColor(light: 0x007132, dark: 0x7CD591)
    /// `oklch(0.48 0.150 305)` / `oklch(0.80 0.126 305)`
    static let gpu = ThemeColor(light: 0x7241A0, dark: 0xD1A9FF)
    /// Pressure and warnings. `oklch(0.48 0.104 70)` / `oklch(0.80 0.130 70)`
    static let pressure = ThemeColor(light: 0x825100, dark: 0xF3AE58)
    /// `oklch(0.48 0.083 210)` / `oklch(0.80 0.130 210)`
    static let fan = ThemeColor(light: 0x006A77, dark: 0x2FD4EC)
    /// A deliberate alert color, outside the uniform lightness.
    static let critical = ThemeColor(light: 0xC01B12, dark: 0xFF8A80)

    /// Opacity of the accent fill behind a top-app row.
    static let rowFillOpacity = 0.14
    static let cardRadius: CGFloat = 10
    static let panelRadius: CGFloat = 14
}
