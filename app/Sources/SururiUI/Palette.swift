import AppKit

/// The colours of the windows. They follow light and dark, the accent colour and the wish for more
/// contrast. Every text can be read on every ground that it stands on. Grounds of paper let nothing
/// through. On glass, what is behind the window shows, so there the texts are measured against the darkest
/// and the lightest that the glass can become.
@MainActor
struct Palette {
    let isDark: Bool
    let increases: Bool
    let material: Material
    private let accentParts: Contrast.Parts

    /// The ground of a window, and that of the parts that only show something.
    let back: NSColor
    let quiet: NSColor
    let label: NSColor
    /// What stands beside the text: dates, numbers, marks.
    let second: NSColor
    let line: NSColor
    /// The ground of the name of a key.
    let cap: NSColor
    /// The band behind what is selected, its head at the edge of the window, and the accent colour as text.
    let tint: NSColor
    let head: NSColor
    let accent: NSColor
    let correction: NSColor
    /// The edge that a dark window needs, and every window with increased contrast.
    let rim: NSColor?

    /// Another colour as the text of a button, such as red for what deletes.
    func text(_ color: NSColor) -> NSColor {
        let end = isDark ? 1.0 : 0.0
        let button = Contrast.mix(Self.parts(back), .init(repeating: end), 0.12)
        return Self.color(Contrast.reach(
            increases ? Contrast.increased : Contrast.enough, Self.parts(color), toward: end, on: [button]))
    }

    /// The second colour on the ground of a window, for text fields, which draw no colour that lets
    /// something through.
    var secondOnBack: NSColor {
        Self.color(Contrast.mix(Self.parts(back), Self.parts(second), second.alphaComponent))
    }

    /// Those of the appearance in which is drawn now.
    static var current: Palette { on(.paper) }

    static func on(_ material: Material) -> Palette {
        let isDark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let (accentColor, increases) = ask()
        let accent = parts(accentColor)
        if let last = last[material], last.isDark == isDark, last.increases == increases, last.accentParts == accent {
            return last
        }
        let new = Palette(
            isDark: isDark, increases: increases, accent: accent, correction: parts(.systemOrange), material: material)
        last[material] = new
        return new
    }
    private static var last: [Material: Palette] = [:]

    /// The accent colour, and whether the person has asked for more contrast. Pictures put their own in.
    static var ask: () -> (accent: NSColor, increases: Bool) = {
        (.controlAccentColor, NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
    }

    init(
        isDark: Bool, increases: Bool, accent: Contrast.Parts, correction: Contrast.Parts, material: Material = .paper
    ) {
        self.material = material
        self.isDark = isDark
        self.increases = increases
        accentParts = accent
        let end = isDark ? 1.0 : 0.0
        let ink = Contrast.Parts(repeating: end)
        let back = isDark ? Contrast.Parts(0x1F, 0x1F, 0x21) / 255 : Contrast.Parts(repeating: 1)
        let quiet = Contrast.mix(back, ink, isDark ? 0.05 : 0.035)
        let goal = increases ? Contrast.increased : Contrast.enough
        let capShare = isDark ? 0.10 : 0.055
        let isGlass = material == .glass
        let veil = isGlass ? Glass.veil(isDark: isDark) : 1
        // The ground of the window as it can be seen.
        let backs = isGlass ? Glass.ends(isDark: isDark).map { Contrast.mix(.init(repeating: $0), back, veil) } : [back]
        // On dark glass the band is of a deep colour, so that light things behind it take less from the texts.
        let isDeep = isGlass && isDark
        let band = isDeep ? Contrast.mix(accent, .zero, 0.35) : accent
        // A light accent colour in a dark window leaves less room for the texts on it.
        let strength = stride(from: isDeep ? 0.5 : isDark ? 0.32 : 0.14, to: 0.04, by: -0.02).first { share in
            Contrast.worst(ink, backs.map { Contrast.mix($0, band, share) }) >= goal * (isGlass ? 1.6 : 1.3)
        } ?? 0.04
        let tints = backs.map { Contrast.mix($0, band, strength) }
        let quiets = isGlass ? backs.map { Contrast.mix($0, back, Glass.quiet) } : [quiet]
        let caps = quiets.map { Contrast.mix($0, ink, capShare) }
        let grounds = backs + quiets + tints + caps
        cap = Self.color(ink, capShare)

        self.back = Self.color(back, veil)
        self.quiet = isGlass ? Self.color(back, Glass.quiet) : Self.color(quiet)
        tint = isGlass ? Self.color(band, strength) : Self.color(tints[0])
        label = increases ? Self.color(ink) : Self.color(ink, isDark ? 0.92 : 0.87)
        // Small and grey is harder to read where something shows through.
        let secondGoal = isGlass ? goal * 1.2 : goal
        let share = stride(from: isDark ? 0.64 : 0.60, to: 1, by: 0.02).first { share in
            grounds.allSatisfy { Contrast.worst(Contrast.mix($0, ink, share), [$0]) >= secondGoal }
        }
        second = Self.color(ink, share ?? 1)
        let lineShare = isDark ? 0.13 : 0.10
        line = Self.color(ink, increases ? 0.5 : isGlass ? lineShare * 1.4 : lineShare)
        head = Self.color(Contrast.reach(increases ? Contrast.enough : Contrast.shape, accent, toward: end, on: backs))
        // Graphite would make the finds fainter than the text around them.
        let isGrey = accent.max() - accent.min() < 0.1
        self.accent = isGrey ? label : Self.color(Contrast.reach(goal, accent, toward: end, on: grounds))
        self.correction = Self.color(Contrast.reach(goal, correction, toward: end, on: grounds))
        rim = increases ? Self.color(ink) : isDark ? Self.color(ink, 0.17) : nil
    }

    static func parts(_ color: NSColor) -> Contrast.Parts {
        guard let color = color.usingColorSpace(.sRGB) else { return .init(repeating: 0.5) }
        return .init(color.redComponent, color.greenComponent, color.blueComponent)
    }

    private static func color(_ parts: Contrast.Parts, _ alpha: Double = 1) -> NSColor {
        NSColor(srgbRed: parts.x, green: parts.y, blue: parts.z, alpha: alpha)
    }

    /// A colour for what AppKit draws by itself.
    static func dynamic(_ color: @escaping @MainActor @Sendable (Palette) -> NSColor) -> NSColor {
        NSColor(name: nil) { look in
            MainActor.assumeIsolated {
                var out = NSColor.clear
                look.performAsCurrentDrawingAppearance { out = color(.current) }
                return out
            }
        }
    }

    // MARK: Shapes

    /// The ground of a window with round corners, and on it what `body` draws and could reach over them.
    /// Texts come after it: a round clip costs time for each of them. On glass the ground is there already.
    func drawWindow(_ bounds: NSRect, radius: CGFloat, _ body: () -> Void = {}) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        if material == .paper {
            back.setFill()
            shape.fill()
        }
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The edge, over all the rest.
    func drawRim(_ bounds: NSRect, radius: CGFloat) {
        guard let rim else { return }
        let width: CGFloat = increases ? 1 : 0.5
        let shape = NSBezierPath(
            roundedRect: bounds.insetBy(dx: width / 2, dy: width / 2), xRadius: radius - width / 2, yRadius: radius - width / 2)
        shape.lineWidth = width
        rim.setStroke()
        shape.stroke()
    }

    /// The band behind a selected row: it comes out of its head at the left edge and ends round.
    func drawBand(_ row: NSRect) {
        // A row of several lines has corners there, so that it does not get too narrow for what is at its end.
        let radius = min(row.height / 2, 18)
        let band = NSBezierPath()
        band.move(to: NSPoint(x: row.minX, y: row.minY))
        band.appendArc(withCenter: NSPoint(x: row.maxX - radius, y: row.minY + radius), radius: radius, startAngle: -90, endAngle: 0)
        band.appendArc(withCenter: NSPoint(x: row.maxX - radius, y: row.maxY - radius), radius: radius, startAngle: 0, endAngle: 90)
        band.line(to: NSPoint(x: row.minX, y: row.maxY))
        band.close()
        tint.setFill()
        band.fill()
        if increases {
            // The tint alone is too faint for who has asked for contrast.
            accent.setStroke()
            band.lineWidth = 1
            band.stroke()
        }
        drawHead(row)
    }

    /// The head alone, which is what can be seen of the band before anything is selected.
    func drawHead(_ row: NSRect) {
        head.setFill()
        NSBezierPath(roundedRect: NSRect(x: row.minX - 4, y: row.minY, width: 9, height: row.height), xRadius: 2.5, yRadius: 2.5).fill()
    }

    /// A symbol of the system, in the middle of a line. It ends at `right`.
    func drawSymbol(_ name: String, _ size: CGFloat, _ color: NSColor, right: CGFloat, middle: CGFloat, weight: NSFont.Weight = .medium) {
        guard let image = Self.symbol(name, size, color, weight) else { return }
        draw(image, x: right - image.size.width, middle: middle)
    }

    /// The same, but it starts at `left`.
    func drawSymbol(_ name: String, _ size: CGFloat, _ color: NSColor, left: CGFloat, middle: CGFloat) {
        guard let image = Self.symbol(name, size, color, .medium) else { return }
        draw(image, x: left, middle: middle)
    }

    private static func symbol(_ name: String, _ size: CGFloat, _ color: NSColor, _ weight: NSFont.Weight) -> NSImage? {
        let look = NSImage.SymbolConfiguration(pointSize: size, weight: weight).applying(.init(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look)
    }

    private func draw(_ image: NSImage, x: CGFloat, middle: CGFloat) {
        let rect = NSRect(origin: NSPoint(x: x, y: middle - image.size.height / 2), size: image.size)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// A space, which has no picture of its own, as a flat bracket.
    func drawSpace(x: CGFloat, width: CGFloat, bottom: CGFloat, _ color: NSColor) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: bottom - 5))
        path.line(to: NSPoint(x: x, y: bottom))
        path.line(to: NSPoint(x: x + width, y: bottom))
        path.line(to: NSPoint(x: x + width, y: bottom - 5))
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }

    func drawLine(_ from: CGFloat, _ to: CGFloat, y: CGFloat) {
        line.setFill()
        NSRect(x: from, y: y, width: to - from, height: 1).fill(using: .sourceOver)
    }
}

/// How much larger than usual the person wants texts to be. The windows are drawn as they are, only larger.
@MainActor
enum TextSize {
    static func scale(body: CGFloat = NSFont.preferredFont(forTextStyle: .body).pointSize) -> CGFloat {
        min(max(body / 13, 1), 2)
    }

    /// Makes `view`, which is as large as its window, draw `size` over all of it.
    static func fit(_ view: NSView, _ size: NSSize) {
        guard let whole = view.superview?.bounds.size else { return }
        if view.frame.size != whole { view.setFrameSize(whole) }
        let now = view.bounds.size
        // AppKit keeps a scale and not the size, so that it comes back a tiny bit different.
        if abs(now.width - size.width) > 0.01 || abs(now.height - size.height) > 0.01 { view.setBoundsSize(size) }
    }
}
