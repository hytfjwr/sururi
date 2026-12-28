import AppKit

/// A line of text for the views of the history search, drawn by its baseline in a flipped view. Its
/// colours are those of the appearance at the time it is made.
struct TextLine {
    let line: CTLine
    let width: CGFloat

    init(_ text: NSAttributedString) { self.init(CTLineCreateWithAttributedString(text)) }

    init(_ text: String, _ font: NSFont, _ color: NSColor) {
        self.init(NSAttributedString(string: text, attributes: Self.attributes(font, color)))
    }

    private init(_ line: CTLine) {
        self.line = line
        width = CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up)
    }

    static func attributes(_ font: NSFont, _ color: NSColor) -> [NSAttributedString.Key: Any] {
        [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor]
    }

    /// The baseline that puts kana and kanji of this size in the middle.
    static func baseline(_ middle: CGFloat, _ font: NSFont) -> CGFloat { (middle + 0.38 * font.pointSize).rounded() }

    /// The line cut to `limit`, with … in these attributes where it was cut.
    func fitting(_ limit: CGFloat, _ font: NSFont, _ color: NSColor, cut: CTLineTruncationType = .end) -> TextLine {
        if width <= limit { return self }
        let dots = TextLine("…", font, color).line
        return CTLineCreateTruncatedLine(line, limit, cut, dots).map(TextLine.init) ?? self
    }

    @MainActor
    func draw(x: CGFloat, baseline: CGFloat) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, context)
    }
}
