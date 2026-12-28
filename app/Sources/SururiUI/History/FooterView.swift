import AppKit

/// The line at the bottom: the keys that can be pressed, the question before deleting, and the note
/// that it did not work.
final class FooterView: NSView {
    enum Content: Equatable {
        case hints, incomplete, asking, failed
    }

    static let height: CGFloat = 30
    private static let font = NSFont.systemFont(ofSize: 11)
    private static let margin: CGFloat = 20
    private static let gap: CGFloat = 18

    var content = Content.hints { didSet { if content != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill(using: .sourceOver)

        let baseline = TextLine.baseline(Self.height / 2, Self.font)
        let hints = content == .asking ? ["⏎ 消す", "esc やめる"] : ["⏎ 貼り付け", "⌘C コピー", "⌘⌫ 削除"]
        var x = bounds.width - Self.margin
        for hint in hints.reversed() {
            let line = TextLine(hint, Self.font, .secondaryLabelColor)
            x -= line.width
            line.draw(x: x, baseline: baseline)
            x -= Self.gap
        }
        let note: String? = switch content {
        case .hints: nil
        case .incomplete: "保存した履歴を読めません。新しい文だけです"
        case .asking: "この文を履歴から消しますか?"
        case .failed: "消せませんでした"
        }
        if let note { TextLine(note, Self.font, .labelColor).draw(x: Self.margin, baseline: baseline) }
    }
}
