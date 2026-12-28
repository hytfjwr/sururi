import AppKit

/// The text of a row and the places of the finds in it. It is cut at the start if the first find
/// would not be seen.
@MainActor
struct RowText {
    static let font = NSFont.systemFont(ofSize: 14)
    static let markFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
    static let selectedMarkFont = NSFont.systemFont(ofSize: 14, weight: .bold)

    /// How much of the text stays in front of a find when the start is cut.
    private static let lead = 6
    /// No row holds more characters than this, so no more are laid out.
    private static let reach = 300

    let text: String
    /// In UTF-16 units of `text`.
    let marks: [NSRange]

    init(_ whole: String, marks: [Range<String.Index>], width: CGFloat) {
        var start = whole.startIndex
        if let first = marks.first {
            let head = RowText(whole, from: start, marks: marks)
            if let mark = head.marks.first, first.upperBound.utf16Offset(in: whole) <= head.text.utf16.count {
                let line = CTLineCreateWithAttributedString(head.styled(.labelColor, mark: .labelColor, Self.markFont))
                let end = CTLineGetOffsetForStringIndex(line, mark.upperBound, nil)
                // Room for the … at the end.
                if end > width - Self.font.pointSize { start = Self.before(first.lowerBound, in: whole) }
            } else {
                start = Self.before(first.lowerBound, in: whole)
            }
        }
        self.init(whole, from: start, marks: marks)
    }

    private static func before(_ index: String.Index, in text: String) -> String.Index {
        text.index(index, offsetBy: -lead, limitedBy: text.startIndex) ?? text.startIndex
    }

    private init(_ whole: String, from start: String.Index, marks: [Range<String.Index>]) {
        var scalars = String.UnicodeScalarView()
        if start > whole.startIndex { scalars.append("…") }
        let dots = scalars.count
        // One UTF-16 unit takes the place of another, so that the finds stay where they are.
        for c in whole[start...].prefix(Self.reach).unicodeScalars {
            scalars.append(c.properties.isWhitespace && c != "\u{3000}" ? " " : c)
        }
        let text = String(scalars)
        let skipped = start.utf16Offset(in: whole)
        let length = text.utf16.count
        self.text = text
        self.marks = marks.compactMap { mark in
            let from = max(mark.lowerBound.utf16Offset(in: whole) - skipped + dots, dots)
            let to = min(mark.upperBound.utf16Offset(in: whole) - skipped + dots, length)
            return from < to ? NSRange(location: from, length: to - from) : nil
        }
    }

    func styled(_ color: NSColor, mark: NSColor, _ markFont: NSFont) -> NSAttributedString {
        let out = NSMutableAttributedString(string: text, attributes: TextLine.attributes(Self.font, color))
        for range in marks { out.setAttributes(TextLine.attributes(markFont, mark), range: range) }
        return out
    }
}
