import AppKit
import SururiCore

/// The rows of the candidate window, drawn by hand: it changes with every key and must not cost
/// anything.
final class CandidateView: NSView {
    struct Row: Equatable {
        /// The key that picks it, if one does.
        var number: Int?
        var text: String
        var tag: Tag?
    }

    enum Tag {
        /// The person has written it before.
        case used
        /// It corrects a mistake in the typing.
        case correction

        var title: String {
            switch self {
            case .used: "履歴"
            case .correction: "もしかして"
            }
        }
    }

    struct Content: Equatable {
        var rows: [Row] = []
        var selected: Int?
        /// The place of the selected one among all, such as 2 / 16.
        var footer: String?
    }

    enum Metrics {
        static let margin: CGFloat = 4
        static let row: CGFloat = 25
        static let footer: CGFloat = 17
        /// Where the numbers end and the texts start, from the edge of the view.
        static let numberEnd: CGFloat = 20
        static let text: CGFloat = 28
        static let trailing: CGFloat = 13
        static let tagGap: CGFloat = 16
        static let minWidth: CGFloat = 150
        static let maxWidth: CGFloat = 480
        static let radius: CGFloat = 9
        /// The height of a full page.
        static let page = margin * 2 + row * 9 + footer
    }

    /// A text laid out once, to be measured and drawn. It takes its colour from the context.
    private struct Line {
        let line: CTLine
        let width: CGFloat

        init(_ text: String, _ font: NSFont) {
            let color = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)
            line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, color: true]))
            width = CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up)
        }

        private init(_ line: CTLine) {
            self.line = line
            width = CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up)
        }

        /// The line with its end cut off if it is wider than `limit`.
        func fitting(_ limit: CGFloat, _ font: NSFont) -> Line {
            if width <= limit { return self }
            return CTLineCreateTruncatedLine(line, limit, .end, Line("…", font).line).map(Line.init) ?? self
        }
    }

    private static let textFont = NSFont.systemFont(ofSize: 15)
    private static let tagFont = NSFont.systemFont(ofSize: 11)
    private static let numberFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
    private static let numbers = (1...9).map { Line(String($0), numberFont) }
    private static let tags = [Tag.used, .correction].reduce(into: [Tag: Line]()) { $0[$1] = Line($1.title, tagFont) }

    /// How far the baseline is below the middle of the characters, as a part of the font's size:
    /// kana and kanji fill their square, and digits stand on the line.
    private static let kanjiDrop: CGFloat = 0.38
    private static let digitDrop: CGFloat = 0.352

    /// Called with the row that was clicked.
    var onPick: (Int) -> Void = { _ in }
    private(set) var content = Content()
    private var texts: [Line] = []
    private var footer: Line?
    private var pressed: Int?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Takes new content and returns the size that it needs.
    func show(_ content: Content) -> NSSize {
        self.content = content
        needsDisplay = true
        texts = []
        var width = Metrics.minWidth
        for row in content.rows {
            let side = Metrics.text + Metrics.trailing + Self.tagWidth(row)
            let text = Line(row.text, Self.textFont).fitting(Metrics.maxWidth - side, Self.textFont)
            texts.append(text)
            width = max(width, side + text.width)
        }
        footer = content.footer.map { Line($0, Self.numberFont) }
        let height = Metrics.margin * 2 + Metrics.row * CGFloat(texts.count) + (footer == nil ? 0 : Metrics.footer)
        return NSSize(width: min(width, Metrics.maxWidth), height: height)
    }

    private static func tagWidth(_ row: Row) -> CGFloat {
        row.tag.flatMap { tags[$0] }.map { $0.width + Metrics.tagGap } ?? 0
    }

    private func frame(ofRow i: Int) -> NSRect {
        NSRect(x: Metrics.margin, y: Metrics.margin + Metrics.row * CGFloat(i), width: bounds.width - Metrics.margin * 2, height: Metrics.row)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        let right = bounds.width - Metrics.trailing
        for (i, row) in content.rows.enumerated() {
            let frame = frame(ofRow: i)
            let isSelected = i == (pressed ?? content.selected)
            if isSelected {
                NSColor.selectedContentBackgroundColor.setFill()
                NSBezierPath(roundedRect: frame, xRadius: 6, yRadius: 6).fill()
            }
            let main = isSelected ? NSColor.alternateSelectedControlTextColor : .labelColor
            let faint = isSelected ? main.withAlphaComponent(0.8) : .secondaryLabelColor

            if let key = row.number, let number = Self.numbers.dropFirst(key - 1).first {
                let y = frame.midY + Self.digitDrop * Self.numberFont.pointSize
                draw(number, faint, at: NSPoint(x: Metrics.numberEnd - number.width, y: y), context)
            }
            draw(texts[i], main, at: NSPoint(x: Metrics.text, y: frame.midY + Self.kanjiDrop * Self.textFont.pointSize), context)
            if let tag = row.tag, let line = Self.tags[tag] {
                // The word tells the mark. The colour only helps to find it.
                let color = tag != .correction ? faint : isSelected ? main : Contrast.text(.systemOrange)
                draw(line, color, at: NSPoint(x: right - line.width, y: frame.midY + Self.kanjiDrop * Self.tagFont.pointSize), context)
            }
        }
        if let footer {
            let middle = bounds.height - Metrics.margin - Metrics.footer / 2
            let y = middle + Self.digitDrop * Self.numberFont.pointSize
            draw(footer, .secondaryLabelColor, at: NSPoint(x: right - footer.width, y: y), context)
        }
    }

    private func draw(_ line: Line, _ color: NSColor, at point: NSPoint, _ context: CGContext) {
        color.setFill()
        context.textPosition = point
        CTLineDraw(line.line, context)
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .list }
    override func accessibilityLabel() -> String? { "候補" }

    /// Made only when something asks for them.
    override func accessibilityChildren() -> [Any]? {
        content.rows.indices.map { i in
            let row = content.rows[i]
            let element = RowElement()
            element.setAccessibilityRole(.staticText)
            element.setAccessibilityParent(self)
            element.setAccessibilityLabel([row.text, row.tag?.title].compactMap { $0 }.joined(separator: "、"))
            element.setAccessibilitySelected(i == content.selected)
            element.setAccessibilityFrame(NSAccessibility.screenRect(fromView: self, rect: frame(ofRow: i)))
            element.onPress = { [weak self] in
                // The rows may have changed since.
                if let self, content.rows.indices.contains(i), content.rows[i] == row { onPick(i) }
            }
            return element
        }
    }

    override func accessibilitySelectedChildren() -> [Any]? {
        accessibilityChildren()?.filter { ($0 as? RowElement)?.isAccessibilitySelected() == true }
    }

    private final class RowElement: NSAccessibilityElement {
        var onPress: @MainActor @Sendable () -> Void = {}
        override func accessibilityPerformPress() -> Bool {
            let press = onPress
            MainActor.assumeIsolated { press() }
            return true
        }
    }

    // MARK: Mouse

    private func row(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return content.rows.indices.first { frame(ofRow: $0).contains(point) }
    }

    override func mouseDown(with event: NSEvent) { press(row(at: event)) }
    override func mouseDragged(with event: NSEvent) { press(row(at: event)) }

    override func mouseUp(with event: NSEvent) {
        press(nil)
        if let row = row(at: event) { onPick(row) }
    }

    private func press(_ row: Int?) {
        if row == pressed { return }
        pressed = row
        needsDisplay = true
    }
}
