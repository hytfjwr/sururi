import AppKit

/// The colours of the welcome: warm red and peach on a pale or on a dark ground. They do not
/// follow the accent colour, since they are those of the mark.
struct WelcomeLook {
    let isDark: Bool
    /// The ground without anything on it, and what is written on it.
    let ground, ink: Int
    /// From the ground through the colours of the grain or of the smoke.
    private let ramp: [Int]
    /// The threads, from their shadow to their light.
    private let silk: [Int]
    /// The stroke that stays, from its start to its end.
    let stroke: (Int, Int)
    private let line: Int

    static let light = WelcomeLook(
        isDark: false, ground: 0xFFF5EE, ink: 0x2A1217,
        ramp: [0xFFF5EE, 0xFFD9D3, 0xF7828C, 0xCF2A48, 0xEE4A50, 0xFF8465, 0xFFBE97, 0xFFE6D2],
        silk: [0x9C1836, 0xC92A48, 0xE8404F, 0xFA6A62, 0xFF9880, 0xFFC4AC],
        stroke: (0xD23047, 0xE24A54), line: 0x9A3B4C)

    static let dark = WelcomeLook(
        isDark: true, ground: 0x140A0D, ink: 0xFFF1EA,
        ramp: [0x140A0D, 0x3A0F2A, 0x8E1840, 0xE23A4E, 0xFF8A6E, 0xFFD2B4, 0xF4584E, 0x7A1430],
        silk: [0x8E1838, 0xC92A48, 0xF04A58, 0xFF7C70, 0xFFAA92, 0xFFDCC8],
        stroke: (0xFF7F86, 0xFFA8A4), line: 0xFFD9CF)

    var plate: NSColor { Self.color(ink) }
    var onPlate: NSColor { Self.color(ground) }
    var label: NSColor { Self.color(ink) }
    var second: NSColor { Self.color(ink, isDark ? 0.72 : 0.74) }
    /// Not to be seen on the ground, but a click on it stays in the window, which lets it through where nothing is.
    var touch: NSColor { Self.color(ground, 0.06) }
    var accent: NSColor { Self.color(stroke.0) }

    static func color(_ hex: Int, _ alpha: Double = 1) -> NSColor {
        let parts = parts(hex)
        return NSColor(srgbRed: Double(parts.x), green: Double(parts.y), blue: Double(parts.z), alpha: alpha)
    }

    static func parts(_ hex: Int, _ alpha: Float = 1) -> Frame.Color {
        Frame.Color(Float(hex >> 16) / 255, Float(hex >> 8 & 255) / 255, Float(hex & 255) / 255, alpha)
    }

    /// A picture with nothing but the colours in it.
    var frame: Frame {
        var frame = Frame()
        let r = ramp.map { Self.parts($0) }, s = silk.map { Self.parts($0) }
        frame.dark = isDark ? 1 : 0
        frame.ramp = .init(a: r[0], b: r[1], c: r[2], d: r[3], e: r[4], f: r[5], g: r[6], h: r[7])
        frame.silk = .init(a: s[0], b: s[1], c: s[2], d: s[3], e: s[4], f: s[5])
        frame.line = Self.parts(line)
        frame.flat = (Self.parts(stroke.0), Self.parts(stroke.1))
        frame.plate = Self.parts(isDark ? 0x26161A : 0xFFFCFA, isDark ? 0.92 : 0.96)
        frame.letter = Self.parts(ink)
        return frame
    }
}
