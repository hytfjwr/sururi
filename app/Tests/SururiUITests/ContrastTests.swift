import AppKit
import Testing
@testable import SururiUI

@MainActor @Suite struct ContrastTests {
    /// The grey of the material by itself, and the one that is counted on.
    private static let looks: [(name: NSAppearance.Name, backs: [Double])] = [
        (.aqua, [0.96, Contrast.lightBack]), (.darkAqua, [0.19, Contrast.darkBack]),
    ]

    private func parts(_ color: NSColor) throws -> [Double] {
        let color = try #require(color.usingColorSpace(.sRGB))
        return [color.redComponent, color.greenComponent, color.blueComponent].map(Double.init)
    }

    /// Whatever accent colour is set on the Mac. The orange is that of もしかして too.
    @Test func everyAccentColourCanBeRead() throws {
        let accents: [NSColor] = [
            .controlAccentColor, .systemBlue, .systemPurple, .systemPink, .systemRed, .systemOrange, .systemYellow, .systemGreen, .systemGray,
        ]
        for (name, backs) in Self.looks {
            try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
                for (accent, increases) in accents.flatMap({ [($0, false), ($0, true)] }) {
                    let text = try! parts(Contrast.text(accent, increases: increases))
                    for back in backs {
                        let ratio = Contrast.ratio(Contrast.luminance(text), Contrast.luminance([back, back, back]))
                        #expect(ratio >= (increases ? 7 : 4.5), "\(accent) in \(name.rawValue) on \(back)")
                    }
                }
            }
        }
    }

    @Test func aColourThatCanBeReadStaysAsItIs() throws {
        let navy = NSColor(srgbRed: 0, green: 0.1, blue: 0.4, alpha: 1)
        try #require(NSAppearance(named: .aqua)).performAsCurrentDrawingAppearance {
            #expect(try! parts(Contrast.text(navy, increases: false)) == parts(navy))
        }
    }

    @Test func theRatioIsThatOfWCAG() {
        #expect(Contrast.ratio(Contrast.luminance([1, 1, 1]), Contrast.luminance([0, 0, 0])) == 21)
        #expect(abs(Contrast.ratio(Contrast.luminance([1, 1, 1]), Contrast.luminance([119 / 255, 119 / 255, 119 / 255])) - 4.48) < 0.01)
    }
}
