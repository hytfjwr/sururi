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
        /// It is in the user dictionary.
        case registered
        /// It corrects a mistake in the typing.
        case correction

        var title: String {
            switch self {
            case .used: "履歴"
            case .registered: "登録"
            case .correction: "もしかして"
            }
        }
    }

    struct Content: Equatable {
        var rows: [Row] = []
        var selected: Int?
        /// The row that Tab selects, while none is.
        var next: Int?
        /// The place of the selected one among all, such as 2 / 16.
        var footer: String?
    }

    enum Metrics {
        static let margin: CGFloat = 6
        static let row: CGFloat = 29
        static let footer: CGFloat = 20
        /// Where the texts start, from the edge of the view: without numbers, and beside them.
        static let text: CGFloat = 17
        static let numberedText: CGFloat = 36
        static let numberEnd: CGFloat = 24
        /// What is free behind a text: usually, before the bracket of a mark, and before its word.
        static let trailing: CGFloat = 16
        static let bracketRoom: CGFloat = 30
        static let tagGap: CGFloat = 24
        /// From the right edge: the line of the bracket, the end of its word, and that of the band.
        static let bracket: CGFloat = 9
        static let tag: CGFloat = 28
        static let band: CGFloat = 7
        static let bracketedBand: CGFloat = 19
        /// How much of the head can be seen less at the top and the bottom while nothing is selected.
        static let headInset: CGFloat = 4
        static let minWidth: CGFloat = 150
        static let maxWidth: CGFloat = 520
        static let radius: CGFloat = 10
        static let glassRadius: CGFloat = 13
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

    private static let textFont = NSFont.systemFont(ofSize: 16.5)
    private static let selectedFont = NSFont.systemFont(ofSize: 16.5, weight: .semibold)
    private static let tagFont = NSFont.systemFont(ofSize: 11, weight: .medium)
    private static let numberFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private static let selectedNumberFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold)
    private static let numbers = (1...9).map { Line(String($0), numberFont) }
    private static let selectedNumbers = (1...9).map { Line(String($0), selectedNumberFont) }
    private static let tags = [Tag.used, .registered, .correction].reduce(into: [Tag: Line]()) { $0[$1] = Line($1.title, tagFont) }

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

    /// Where the texts start now.
    var textStart: CGFloat { content.selected == nil ? Metrics.text : Metrics.numberedText }

    /// Takes new content and returns the size that it needs.
    func show(_ content: Content) -> NSSize {
        self.content = content
        needsDisplay = true
        texts = []
        var width = Metrics.minWidth
        for (i, row) in content.rows.enumerated() {
            let isSelected = i == content.selected
            let side = textStart + room(i)
            let whole = Line(row.text, isSelected ? Self.selectedFont : Self.textFont)
            var needed = whole.width
            if content.selected != nil, !isSelected, Self.growsWhenSelected(row.text) {
                // The window must not become wider when this row is selected.
                needed = max(needed, Line(row.text, Self.selectedFont).width)
            }
            texts.append(whole.fitting(Metrics.maxWidth - side, isSelected ? Self.selectedFont : Self.textFont))
            width = max(width, side + needed)
        }
        footer = content.footer.map { Line($0, Self.numberFont) }
        let height = Metrics.margin * 2 + Metrics.row * CGFloat(texts.count) + (footer == nil ? 0 : Metrics.footer)
        return NSSize(width: min(width, Metrics.maxWidth), height: height)
    }

    /// Kana and kanji are as wide in every weight, other characters are not.
    private static func growsWhenSelected(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value < 0x3000 }
    }

    /// Whether the mark of this row is not that of the row above, so that its word stands here.
    private func startsRun(_ i: Int) -> Bool {
        content.rows[i].tag != nil && (i == 0 || content.rows[i - 1].tag != content.rows[i].tag)
    }

    /// What must stay free on the right of a text.
    private func room(_ i: Int) -> CGFloat {
        guard let tag = content.rows[i].tag else { return Metrics.trailing }
        guard startsRun(i), let word = Self.tags[tag] else { return Metrics.bracketRoom }
        return Metrics.tag + word.width + Metrics.tagGap
    }

    private func frame(ofRow i: Int) -> NSRect {
        NSRect(x: 0, y: Metrics.margin + Metrics.row * CGFloat(i), width: bounds.width, height: Metrics.row)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let palette = self.palette
        let radius = palette.material == .glass ? Metrics.glassRadius : Metrics.radius
        context.saveGState()
        let selected = pressed ?? content.selected
        palette.drawWindow(bounds, radius: radius) {
            if let selected, content.rows.indices.contains(selected) {
                let end = content.rows[selected].tag == nil ? Metrics.band : Metrics.bracketedBand
                let frame = frame(ofRow: selected)
                palette.drawBand(NSRect(x: 0, y: frame.minY, width: bounds.width - end, height: frame.height))
            } else if let next = content.next, content.rows.indices.contains(next) {
                palette.drawHead(frame(ofRow: next).insetBy(dx: 0, dy: Metrics.headInset))
            }
        }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (i, row) in content.rows.enumerated() {
            let frame = frame(ofRow: i)
            let isSelected = i == selected
            if let key = row.number, let number = (isSelected ? Self.selectedNumbers : Self.numbers).dropFirst(key - 1).first {
                let y = frame.midY + Self.digitDrop * Self.numberFont.pointSize
                draw(number, isSelected ? palette.accent : palette.second, at: NSPoint(x: Metrics.numberEnd - number.width, y: y), context)
            }
            draw(texts[i], palette.label, at: NSPoint(x: textStart, y: frame.midY + Self.kanjiDrop * Self.textFont.pointSize), context)
        }
        drawTags(palette, context)
        if let footer {
            let middle = bounds.height - Metrics.margin - Metrics.footer / 2 + 2
            let y = middle + Self.digitDrop * Self.numberFont.pointSize
            draw(footer, palette.second, at: NSPoint(x: textStart, y: y), context)
        }
        palette.drawRim(bounds, radius: radius)
        context.restoreGState()
    }

    /// One bracket for each run of rows with the same mark, and its word once. The word tells the mark.
    /// The colour and the dots only help to find it.
    private func drawTags(_ palette: Palette, _ context: CGContext) {
        var start = 0
        while start < content.rows.count {
            let tag = content.rows[start].tag
            let end = content.rows[start...].firstIndex { $0.tag != tag } ?? content.rows.count
            if let tag, let word = Self.tags[tag] {
                let isCorrection = tag == .correction
                let color = isCorrection ? palette.correction : palette.second
                let x = bounds.width - Metrics.bracket
                context.saveGState()
                let (top, bottom) = (frame(ofRow: start).minY + 5, frame(ofRow: end - 1).maxY - 5)
                context.addLines(between: [
                    CGPoint(x: x - 5, y: top), CGPoint(x: x, y: top), CGPoint(x: x, y: bottom), CGPoint(x: x - 5, y: bottom),
                ])
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.setLineWidth(isCorrection ? 2 : 1.5)
                context.setLineDash(phase: 0, lengths: isCorrection ? [0.1, 4.2] : [])
                (isCorrection || palette.increases ? color : color.withAlphaComponent(color.alphaComponent / 2)).setStroke()
                context.strokePath()
                context.restoreGState()
                let y = frame(ofRow: start).midY + Self.kanjiDrop * Self.tagFont.pointSize
                draw(word, color, at: NSPoint(x: bounds.width - Metrics.tag - word.width, y: y), context)
            }
            start = end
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
