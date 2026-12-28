import AppKit

/// The selected sentence as a whole, with its date. It always has room for three lines, so that the
/// window keeps its height.
final class DetailView: NSView {
    struct Content: Equatable {
        var text: String
        var date: DateText
    }

    static let height: CGFloat = 72
    static let lines = 3
    private static let leading: CGFloat = 21
    private static let first: CGFloat = 20
    private static let yearFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    /// Three lines never hold more characters than this, so no more are laid out.
    private static let reach = 1000

    var content: Content? { didSet { if content != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    override func isAccessibilityElement() -> Bool { content != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { "選んでいる文" }
    override func accessibilityValue() -> Any? {
        content.map { "\($0.text)、\($0.date.year ?? "")\($0.date.date) \($0.date.clock)" }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let content else { return }
        let palette = Palette.current
        func baseline(_ line: Int) -> CGFloat { TextLine.baseline(Self.first + Self.leading * CGFloat(line), RowText.font) }
        SentenceCell.draw(content.date, day: content.date.date, palette, baseline(0))
        if let year = content.date.year {
            TextLine(year, Self.yearFont, palette.second).draw(x: HistoryView.margin, baseline: baseline(1))
        }
        let lines = Self.lines(content.text, palette.label, width: bounds.width - HistoryView.axis - HistoryView.margin)
        for (i, line) in lines.enumerated() { line.draw(x: HistoryView.axis, baseline: baseline(i)) }
    }

    /// The text broken into lines. The last one ends with … if there is more.
    static func lines(_ whole: String, _ color: NSColor, width: CGFloat) -> [TextLine] {
        let text = NSAttributedString(string: String(whole.prefix(reach)), attributes: TextLine.attributes(RowText.font, color))
        let setter = CTTypesetterCreateWithAttributedString(text)
        var out: [TextLine] = []
        var start = 0
        while start < text.length, out.count < lines {
            let count = CTTypesetterSuggestLineBreak(setter, start, width)
            guard count > 0 else { break }
            let isLast = out.count == lines - 1 && start + count < text.length
            let range = NSRange(location: start, length: isLast ? text.length - start : count)
            // A line break has no picture of its own.
            let part = NSMutableAttributedString(attributedString: text.attributedSubstring(from: range))
            for (breaks, space) in [("\r\n", " "), ("\n", " "), ("\r", " ")] {
                part.mutableString.replaceOccurrences(of: breaks, with: space, range: NSRange(location: 0, length: part.length))
            }
            out.append(TextLine(part).fitting(width, RowText.font, color))
            start += count
        }
        return out
    }
}
