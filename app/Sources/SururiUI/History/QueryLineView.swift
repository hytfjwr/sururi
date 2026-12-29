import AppKit

/// The line at the top with what is typed. It is not a text field: an input method cannot type into
/// one with itself.
final class QueryLineView: NSView {
    struct Content: Equatable {
        var shown = ""
        /// In UTF-16 units of `shown`.
        var cursor = 0
        /// The keys, if they are searched as well and say more than what is shown.
        var keys: String?

        init() {}

        init(shown: String, cursor: Int, query: String) {
            self.shown = shown
            self.cursor = cursor
            let says = query != shown && query.contains { $0.isASCII && $0.isLetter }
            keys = says ? query : nil
        }
    }

    static let height: CGFloat = 54
    private static let title = "履歴を探す"
    private static let font = NSFont.systemFont(ofSize: 22, weight: .medium)
    private static let keysFont = NSFont.systemFont(ofSize: 12)
    private static let titleFont = NSFont.systemFont(ofSize: 22)
    /// Right after the magnifier.
    static let textStart = HistoryView.margin + 32
    /// What the picture of the magnifier leaves free on its left.
    private static let bearing: CGFloat = 2
    private static let keysGap: CGFloat = 12
    private static let keysWidth: CGFloat = 200
    private static let caret = NSSize(width: 2, height: 24)

    var content = Content() {
        didSet {
            isCaretOn = true
            needsDisplay = true
        }
    }
    private var isCaretOn = true
    private var blinking: Task<Void, Never>?

    override var isFlipped: Bool { true }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    override func accessibilityLabel() -> String? { Self.title }
    override func accessibilityValue() -> Any? { content.shown }
    override func isAccessibilityFocused() -> Bool { window?.isKeyWindow == true }

    func startBlinking() {
        stopBlinking()
        blinking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(530))
                guard !Task.isCancelled, let self else { return }
                isCaretOn.toggle()
                needsDisplay = true
            }
        }
    }

    func stopBlinking() {
        blinking?.cancel()
        blinking = nil
        isCaretOn = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let middle = Self.height / 2
        let baseline = TextLine.baseline(middle, Self.font)
        let palette = Palette.current
        var right = bounds.width - HistoryView.margin
        palette.drawSymbol("magnifyingglass", 17, palette.second, left: HistoryView.margin - Self.bearing, middle: middle)

        if let keys = content.keys {
            let line = TextLine(keys, Self.keysFont, palette.second)
                .fitting(Self.keysWidth, Self.keysFont, palette.second, cut: .start)
            line.draw(x: right - line.width, baseline: baseline)
            right -= line.width + Self.keysGap
        }

        let text = TextLine(content.shown, Self.font, palette.label)
        let cursor = CTLineGetOffsetForStringIndex(text.line, content.cursor, nil)
        let room = right - Self.textStart - Self.caret.width
        // A long line moves left until the cursor is in sight.
        let shift = max(0, cursor - room)

        NSGraphicsContext.saveGraphicsState()
        NSRect(x: Self.textStart, y: 0, width: right - Self.textStart, height: Self.height).clip()
        if content.shown.isEmpty {
            TextLine(Self.title, Self.titleFont, palette.second).draw(x: Self.textStart + 4, baseline: baseline)
        } else {
            text.draw(x: Self.textStart - shift, baseline: baseline)
        }
        if isCaretOn {
            palette.head.setFill()
            NSRect(x: Self.textStart + cursor - shift, y: middle - Self.caret.height / 2,
                   width: Self.caret.width, height: Self.caret.height).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
