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

    /// The text broken into at most `limit` lines. The last one ends with … if there is more.
    static func lines(_ whole: String, _ font: NSFont, _ color: NSColor, width: CGFloat, limit: Int) -> [TextLine] {
        // The narrowest characters are about a fifth as wide as high. No more are laid out than can be seen.
        let reach = Int(width / font.pointSize * 6) * limit
        let text = NSAttributedString(string: String(whole.prefix(reach)), attributes: attributes(font, color))
        let setter = CTTypesetterCreateWithAttributedString(text)
        var out: [TextLine] = []
        var start = 0
        while start < text.length, out.count < limit {
            let count = CTTypesetterSuggestLineBreak(setter, start, width)
            guard count > 0 else { break }
            let isCut = out.count == limit - 1 && start + count < text.length
            let range = NSRange(location: start, length: isCut ? text.length - start : count)
            // A line break has no picture of its own.
            let part = NSMutableAttributedString(attributedString: text.attributedSubstring(from: range))
            for breaks in ["\r\n", "\n", "\r"] {
                part.mutableString.replaceOccurrences(of: breaks, with: " ", range: NSRange(location: 0, length: part.length))
            }
            let line = TextLine(part)
            out.append(isCut ? line.fitting(width, font, color) : line)
            start += count
        }
        return out
    }

    @MainActor
    func draw(x: CGFloat, baseline: CGFloat) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, context)
    }
}
