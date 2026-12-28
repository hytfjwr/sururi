import AppKit
import Testing
@testable import SururiUI

@MainActor @Suite struct ContrastTests {
    /// The accent colours that can be set, graphite too, and two that nobody could read by themselves.
    private static let accents: [NSColor] = [
        .controlAccentColor, .systemBlue, .systemPurple, .systemPink, .systemRed, .systemOrange, .systemYellow, .systemGreen,
        .systemGray, .white, .black,
    ]

    private static func palettes() -> [(Palette, String)] {
        [NSAppearance.Name.aqua, .darkAqua].flatMap { name in
            accents.flatMap { accent in
                [false, true].map { increases in
                    var palette: Palette!
                    NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                        palette = Palette(
                            isDark: name == .darkAqua, increases: increases, accent: Palette.parts(accent),
                            correction: Palette.parts(.systemOrange))
                    }
                    return (palette, "\(accent) in \(name.rawValue)\(increases ? ", increased" : "")")
                }
            }
        }
    }

    /// A colour as it is seen on this ground.
    private static func seen(_ color: NSColor, on ground: NSColor) -> Contrast.Parts {
        Contrast.mix(Palette.parts(ground), Palette.parts(color), color.usingColorSpace(.sRGB)!.alphaComponent)
    }

    /// Dates, numbers, marks, finds and the sentences themselves, wherever they stand.
    @Test func everyTextCanBeReadOnEveryGround() {
        for (palette, name) in Self.palettes() {
            let cap = Self.seen(palette.cap, on: palette.quiet)
            let onCap = Contrast.worst(Contrast.mix(cap, Palette.parts(palette.second), palette.second.alphaComponent), [cap])
            #expect(onCap >= (palette.increases ? 7 : 4.5), "the name of a key, \(name)")
            for ground in [palette.back, palette.quiet, palette.tint] {
                for text in [palette.label, palette.second, palette.accent, palette.correction] {
                    let ratio = Contrast.worst(Self.seen(text, on: ground), [Palette.parts(ground)])
                    #expect(ratio >= (palette.increases ? 7 : 4.5), "\(text) on \(ground), \(name)")
                }
            }
        }
    }

    @Test func theHeadOfTheBandCanBeSeen() {
        for (palette, name) in Self.palettes() {
            #expect(Contrast.worst(Palette.parts(palette.head), [Palette.parts(palette.back)]) >= (palette.increases ? 4.5 : 3), "\(name)")
        }
    }

    @Test func aColourThatCanBeReadStaysAsItIs() {
        let navy = Contrast.Parts(0, 0.1, 0.4)
        #expect(Contrast.reach(4.5, navy, toward: 0, on: [Contrast.Parts(repeating: 1)]) == navy)
    }

    @Test func theRatioIsThatOfWCAG() {
        func ratio(_ a: Double, _ b: Double) -> Double {
            Contrast.ratio(Contrast.luminance(.init(repeating: a)), Contrast.luminance(.init(repeating: b)))
        }
        #expect(ratio(1, 0) == 21 && abs(ratio(1, 119 / 255) - 4.48) < 0.01)
    }

    @Test func thePaletteFollowsTheAppearance() {
        func current(_ name: NSAppearance.Name) -> Palette {
            var palette: Palette!
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance { palette = .current }
            return palette
        }
        #expect(!current(.aqua).isDark && current(.darkAqua).isDark && !current(.aqua).isDark)
        #expect(current(.darkAqua).back != current(.aqua).back)
    }
}
