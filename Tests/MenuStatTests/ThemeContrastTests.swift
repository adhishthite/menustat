import AppKit
import XCTest
@testable import MenuStatApp

/// WCAG 2.1 contrast of every token pair that the app draws, in both appearances.
@MainActor
final class ThemeContrastTests: XCTestCase {
    private struct RGB {
        let red, green, blue: Double

        /// `self` at `alpha` over an opaque color.
        func over(_ base: RGB, alpha: Double) -> RGB {
            RGB(
                red: red * alpha + base.red * (1 - alpha),
                green: green * alpha + base.green * (1 - alpha),
                blue: blue * alpha + base.blue * (1 - alpha)
            )
        }

        var luminance: Double {
            func linear(_ channel: Double) -> Double {
                channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        func contrast(with other: RGB) -> Double {
            let (high, low) = (max(luminance, other.luminance), min(luminance, other.luminance))
            return (high + 0.05) / (low + 0.05)
        }
    }

    private let accents: [(String, ThemeColor)] = [
        ("cpu", Theme.cpu), ("memory", Theme.memory), ("gpu", Theme.gpu),
        ("pressure", Theme.pressure), ("fan", Theme.fan), ("critical", Theme.critical)
    ]
    private let appearances: [NSAppearance.Name] = [.aqua, .darkAqua]

    private func resolve(_ color: ThemeColor, _ name: NSAppearance.Name) throws -> RGB {
        var resolved: NSColor?
        try XCTUnwrap(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
            resolved = color.nsColor.usingColorSpace(.sRGB)
        }
        let sRGB = try XCTUnwrap(resolved)
        XCTAssertEqual(sRGB.alphaComponent, 1, "Tokens are opaque")
        return RGB(red: sRGB.redComponent, green: sRGB.greenComponent, blue: sRGB.blueComponent)
    }

    func testContrastMathMatchesKnownValues() {
        let black = RGB(red: 0, green: 0, blue: 0)
        let white = RGB(red: 1, green: 1, blue: 1)
        let gray = RGB(red: 119.0 / 255, green: 119.0 / 255, blue: 119.0 / 255)

        XCTAssertEqual(black.contrast(with: white), 21, accuracy: 0.001)
        XCTAssertEqual(gray.contrast(with: white), 4.48, accuracy: 0.01)
    }

    func testLightAndDarkResolveToDifferentColors() throws {
        XCTAssertGreaterThan(try resolve(Theme.canvas, .aqua).luminance, 0.8)
        XCTAssertLessThan(try resolve(Theme.canvas, .darkAqua).luminance, 0.05)
    }

    func testTextAndAccentTokensMeetAAOnEverySurface() throws {
        let text = [("textPrimary", Theme.textPrimary), ("textSecondary", Theme.textSecondary)] + accents
        for appearance in appearances {
            let card = try resolve(Theme.card, appearance)
            var surfaces = try [
                ("canvas", resolve(Theme.canvas, appearance)),
                ("card", card),
                ("selected", resolve(Theme.selected, appearance))
            ]
            // App rows are tinted fills on a card.
            for (name, tint) in accents {
                try surfaces.append(("\(name) row", resolve(tint, appearance).over(card, alpha: Theme.rowFillOpacity)))
            }

            for (textName, token) in text {
                let foreground = try resolve(token, appearance)
                for (surfaceName, surface) in surfaces {
                    let ratio = foreground.contrast(with: surface)
                    XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(textName) on \(surfaceName) in \(appearance.rawValue)")
                }
            }
        }
    }

    func testBarTintsMeetNonTextContrastOnTheTrack() throws {
        for appearance in appearances {
            let track = try resolve(Theme.track, appearance)
            for (name, tint) in accents {
                let ratio = try resolve(tint, appearance).contrast(with: track)
                XCTAssertGreaterThanOrEqual(ratio, 3, "\(name) on track in \(appearance.rawValue)")
            }
        }
    }
}
