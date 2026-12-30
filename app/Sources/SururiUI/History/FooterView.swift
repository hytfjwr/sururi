import AppKit

/// The line at the bottom: how many were found and the keys that can be pressed, the question before
/// deleting, and what went wrong.
final class FooterView: NSView {
    enum Content: Equatable {
        /// How many were found, once that is known.
        case results(String?)
        /// Nothing is in the list.
        case empty
        case incomplete, asking, failed

        var note: String? {
            switch self {
            case .results, .empty: nil
            case .incomplete: "保存した履歴を読めません。新しい文だけです"
            case .asking: "この文を履歴から消しますか?"
            case .failed: "消せませんでした"
            }
        }

        /// What stands behind the note, smaller.
        fileprivate var warning: String? { self == .asking ? "元には戻せません。" : nil }

        /// The keys as they are drawn, with what they do.
        fileprivate var hints: [(key: String, does: String)] {
            switch self {
            case .results, .incomplete, .failed: [("⏎", "貼り付け"), ("⌘C", "コピー"), ("⌘⌫", "削除")]
            case .asking: [("⏎", "消す"), ("esc", "やめる")]
            case .empty: [("esc", "閉じる")]
            }
        }

        /// The keys, by their names.
        var keys: String {
            switch self {
            case .results, .incomplete, .failed: "Enter で貼り付け、Command-C でコピー、Command-Delete で削除"
            case .asking: "Enter で消す、Esc でやめる"
            case .empty: "Esc で閉じる"
            }
        }

        /// Everything that stands here, to be read out.
        fileprivate var spoken: String {
            if self == .asking { return question }
            var count: String?
            if case .results(let all) = self { count = all }
            return [count, note, keys].compactMap { $0 }.joined(separator: "、")
        }

        /// The question with all that has to be known for an answer.
        var question: String { [note, warning, keys].compactMap { $0 }.joined(separator: " ") }
    }

    static let height: CGFloat = 36
    private static let font = NSFont.systemFont(ofSize: 11)
    private static let countFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private static let keyFont = NSFont.systemFont(ofSize: 10.5, weight: .medium)
    private static let noteFont = NSFont.systemFont(ofSize: 12)
    private static let questionFont = NSFont.systemFont(ofSize: 13, weight: .bold)
    private static let cap = NSSize(width: 20, height: 18)
    private static let capGap: CGFloat = 6
    private static let gap: CGFloat = 16

    var content = Content.results(nil) { didSet { if content != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { content.spoken }

    override func draw(_ dirtyRect: NSRect) {
        let palette = self.palette
        drawHints(palette)
        let middle = bounds.midY
        switch content {
        case .results(let count):
            guard let count else { return }
            TextLine(count, Self.countFont, palette.second)
                .draw(x: HistoryView.margin, baseline: TextLine.baseline(middle, Self.countFont))
        case .empty:
            break
        case .asking:
            palette.drawSymbol("trash", 13, palette.label, right: HistoryView.columnEnd, middle: middle)
            let question = TextLine(content.note ?? "", Self.questionFont, palette.label)
            question.draw(x: HistoryView.axis, baseline: TextLine.baseline(middle, Self.questionFont))
            TextLine(content.warning ?? "", Self.noteFont, palette.second)
                .draw(x: HistoryView.axis + question.width + 8, baseline: TextLine.baseline(middle, Self.noteFont))
        case .incomplete, .failed:
            palette.drawSymbol("exclamationmark.triangle", 13, palette.correction, right: HistoryView.margin + 16, middle: middle)
            TextLine(content.note ?? "", Self.noteFont, palette.label)
                .draw(x: HistoryView.margin + 22, baseline: TextLine.baseline(middle, Self.noteFont))
        }
    }

    /// From the right edge to the left.
    private func drawHints(_ palette: Palette) {
        let middle = bounds.midY
        var x = bounds.width - HistoryView.margin
        for hint in content.hints.reversed() {
            let does = TextLine(hint.does, Self.font, palette.second)
            x -= does.width
            does.draw(x: x, baseline: TextLine.baseline(middle, Self.font))
            let key = TextLine(hint.key, Self.keyFont, palette.second)
            let width = max(Self.cap.width, key.width + 10)
            x -= Self.capGap + width
            let cap = NSBezierPath(
                roundedRect: NSRect(x: x, y: middle - Self.cap.height / 2, width: width, height: Self.cap.height), xRadius: 4.5, yRadius: 4.5)
            palette.cap.setFill()
            cap.fill()
            if palette.increases {
                palette.second.setStroke()
                cap.stroke()
            }
            key.draw(x: x + (width - key.width) / 2, baseline: TextLine.baseline(middle, Self.keyFont))
            x -= Self.gap
        }
    }
}
