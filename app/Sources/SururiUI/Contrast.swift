import AppKit

/// How well a colour can be told from what is behind it, as WCAG defines it.
enum Contrast {
    /// What WCAG asks for text, and what it asks at the higher level, for increased contrast.
    static let enough = 4.5
    static let increased = 7.0
    /// For what is not text, such as the head of the band.
    static let shape = 3.0

    typealias Parts = SIMD3<Double>

    /// The colour, mixed with black or white (`end`) as far as it needs to be told from all of `backs`.
    static func reach(_ goal: Double, _ color: Parts, toward end: Double, on backs: [Parts]) -> Parts {
        for step in 0..<20 {
            let mixed = mix(color, Parts(repeating: end), Double(step) / 20)
            if worst(mixed, backs) >= goal { return mixed }
        }
        return Parts(repeating: end)
    }

    static func mix(_ from: Parts, _ to: Parts, _ share: Double) -> Parts { from + (to - from) * share }

    static func worst(_ color: Parts, _ backs: [Parts]) -> Double {
        backs.map { ratio(luminance(color), luminance($0)) }.min() ?? 21
    }

    /// The contrast of two luminances, from 1 to 21.
    static func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    /// The luminance of red, green and blue in sRGB.
    static func luminance(_ parts: Parts) -> Double {
        func light(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * light(parts.x) + 0.7152 * light(parts.y) + 0.0722 * light(parts.z)
    }
}
