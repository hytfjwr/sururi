import AppKit

/// Colours that say something, such as the accent colour, made fit for small text.
enum Contrast {
    /// What WCAG asks for text, and what it asks at the higher level, for increased contrast.
    static let enough = 4.5
    static let increased = 7.0
    /// The windows let some of what is behind them through. These are the greys, as parts of white, that
    /// are counted on, a bit worse than the materials are by themselves.
    static let lightBack = 0.90
    static let darkBack = 0.25

    /// The colour, as far as needed darker on a light window and lighter on a dark one. It is that of the
    /// appearance in which is drawn now. `increases` is whether the person has asked for more contrast.
    static func text(
        _ color: NSColor, increases: Bool = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    ) -> NSColor {
        let isDark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let goal = increases ? increased : enough
        guard let color = color.usingColorSpace(.sRGB) else { return .labelColor }
        let parts = [color.redComponent, color.greenComponent, color.blueComponent].map(Double.init)
        let back = luminance([Double](repeating: isDark ? darkBack : lightBack, count: 3))
        let end = isDark ? 1.0 : 0.0
        for step in 0...20 {
            let share = Double(step) / 20
            let mixed = parts.map { $0 + (end - $0) * share }
            if ratio(luminance(mixed), back) >= goal {
                return NSColor(srgbRed: mixed[0], green: mixed[1], blue: mixed[2], alpha: 1)
            }
        }
        return .labelColor
    }

    /// The contrast of two luminances, from 1 to 21, as WCAG defines it.
    static func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    /// The luminance of red, green and blue in sRGB.
    static func luminance(_ parts: [Double]) -> Double {
        let light = parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * light[0] + 0.7152 * light[1] + 0.0722 * light[2]
    }
}
