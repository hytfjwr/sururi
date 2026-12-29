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

    /// The glass of macOS over a screen of one colour, as red, green and blue of sRGB. They were read from
    /// photographs of windows with nothing but the glass on them, on macOS 27.3 with the clearest glass that can
    /// be set, which lets the most through. Dark glass is lighter in a low window, so that is the one here.
    private static let glass: [(behind: String, light: Contrast.Parts, dark: Contrast.Parts)] = [
        ("black", .init(0.40, 0.40, 0.40), .init(0.08, 0.08, 0.08)), ("white", .init(0.93, 0.93, 0.93), .init(0.71, 0.71, 0.71)),
        ("grey", .init(0.67, 0.67, 0.67), .init(0.50, 0.50, 0.50)), ("navy", .init(0.43, 0.37, 0.85), .init(0.08, 0.06, 0.58)),
        ("red", .init(1.00, 0.37, 0.24), .init(1.00, 0.00, 0.00)), ("green", .init(0.00, 1.00, 0.00), .init(0.00, 0.81, 0.00)),
        ("blue", .init(0.57, 0.37, 1.00), .init(0.24, 0.09, 1.00)), ("yellow", .init(0.95, 0.96, 0.00), .init(0.74, 0.74, 0.00)),
        ("cyan", .init(0.00, 0.99, 0.99), .init(0.00, 0.77, 0.77)), ("magenta", .init(1.00, 0.31, 1.00), .init(1.00, 0.00, 1.00)),
    ]

    @Test func everyTextCanBeReadOnGlass() {
        for isDark in [false, true] {
            for accent in Self.accents {
                let palette = Palette(
                    isDark: isDark, increases: false, accent: Palette.parts(accent), correction: Palette.parts(.systemOrange),
                    material: .glass)
                // What is less important must not look heavier than the candidates.
                #expect(palette.second.alphaComponent < palette.label.alphaComponent - 0.05, "\(accent)")
                for (behind, light, dark) in Self.glass {
                    let name = "\(accent) over \(behind), \(isDark ? "dark" : "light")"
                    let ground = Self.over(isDark ? dark : light, palette.back)
                    let quiet = Self.over(ground, palette.quiet)
                    #expect(Contrast.worst(Palette.parts(palette.head), [ground]) >= 3, "the head, \(name)")
                    for place in [ground, quiet, Self.over(ground, palette.tint), Self.over(quiet, palette.cap)] {
                        func ratio(_ text: NSColor) -> Double { Contrast.worst(Self.over(place, text), [place]) }
                        #expect(ratio(palette.label) >= 5.8 && ratio(palette.second) >= 5, "\(place), \(name)")
                        #expect(ratio(palette.accent) >= 4.5 && ratio(palette.correction) >= 4.5, "\(place), \(name)")
                    }
                }
            }
        }
    }

    /// macOS may turn the glass dark or light by itself for what is behind it. Should the texts not hear of it,
    /// what the person came to read can still be read.
    @Test func theMainTextsCanBeReadWhereOnlyTheGlassHasTurned() {
        for isDark in [false, true] {
            for accent in Self.accents {
                let palette = Palette(
                    isDark: isDark, increases: false, accent: Palette.parts(accent), correction: Palette.parts(.systemOrange),
                    material: .glass)
                for (behind, light, dark) in Self.glass {
                    let ground = Self.over(isDark ? light : dark, palette.back)
                    let quiet = Self.over(ground, palette.quiet)
                    for place in [ground, quiet, Self.over(ground, palette.tint)] {
                        let label = Contrast.worst(Self.over(place, palette.label), [place])
                        let second = Contrast.worst(Self.over(place, palette.second), [place])
                        #expect(label >= 4.5 && second >= 4, "\(accent) over \(behind), \(isDark ? "dark" : "light")")
                    }
                }
            }
        }
    }

    /// A colour that lets something through, on what is below it.
    private static func over(_ ground: Contrast.Parts, _ color: NSColor) -> Contrast.Parts {
        Contrast.mix(ground, Palette.parts(color), color.alphaComponent)
    }

    /// The band must stand out from the glass, or the selected row cannot be found.
    @Test func theBandCanBeSeenOnGlass() {
        for isDark in [false, true] {
            for accent in Self.accents where accent != .white && accent != .black {
                let palette = Palette(
                    isDark: isDark, increases: false, accent: Palette.parts(accent), correction: Palette.parts(.systemOrange),
                    material: .glass)
                #expect(palette.tint.alphaComponent > 0.09, "\(accent), \(isDark ? "dark" : "light")")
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
