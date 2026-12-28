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

    static let height: CGFloat = 44
    private static let title = "履歴を探す"
    private static let font = NSFont.systemFont(ofSize: 18)
    private static let keysFont = NSFont.systemFont(ofSize: 12)
    private static let margin: CGFloat = 20
    private static let textStart: CGFloat = 50
    private static let keysGap: CGFloat = 12
    private static let keysWidth: CGFloat = 200
    private static let caret = NSSize(width: 2, height: 22)
    private static let icon = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)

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
        var right = bounds.width - Self.margin
        drawIcon(middle)

        if let keys = content.keys {
            let line = TextLine(keys, Self.keysFont, .secondaryLabelColor)
                .fitting(Self.keysWidth, Self.keysFont, .secondaryLabelColor, cut: .start)
            line.draw(x: right - line.width, baseline: baseline)
            right -= line.width + Self.keysGap
        }

        let text = TextLine(content.shown, Self.font, .labelColor)
        let cursor = CTLineGetOffsetForStringIndex(text.line, content.cursor, nil)
        let room = right - Self.textStart - Self.caret.width
        // A long line moves left until the cursor is in sight.
        let shift = max(0, cursor - room)

        NSGraphicsContext.saveGraphicsState()
        NSRect(x: Self.textStart, y: 0, width: right - Self.textStart, height: Self.height).clip()
        if content.shown.isEmpty {
            TextLine(Self.title, Self.font, .placeholderTextColor).draw(x: Self.textStart + 3, baseline: baseline)
        } else {
            text.draw(x: Self.textStart - shift, baseline: baseline)
        }
        if isCaretOn {
            NSColor.controlAccentColor.setFill()
            NSRect(x: Self.textStart + cursor - shift, y: middle - Self.caret.height / 2,
                   width: Self.caret.width, height: Self.caret.height).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill(using: .sourceOver)
    }

    /// Drawn here, so that its colour is that of the appearance like the rest.
    private func drawIcon(_ middle: CGFloat) {
        let symbol = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
            .applying(.init(paletteColors: [.systemGray]))
        guard let image = Self.icon?.withSymbolConfiguration(symbol) else { return }
        let size = image.size
        let rect = NSRect(x: Self.margin, y: (middle - size.height / 2).rounded(), width: size.width, height: size.height)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
