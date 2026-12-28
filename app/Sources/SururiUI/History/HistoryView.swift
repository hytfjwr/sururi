import AppKit

/// What the history search window shows: the query line, the list and the footer.
final class HistoryView: NSView {
    static let size = NSSize(
        width: 600, height: QueryLineView.height + SentenceList.rowHeight * CGFloat(SentenceList.rows) + FooterView.height)
    private static let font = NSFont.systemFont(ofSize: 13)
    private static let margin: CGFloat = 20

    let queryLine: QueryLineView
    let list: SentenceList
    let footer: FooterView
    /// What stands in the middle of an empty list.
    var message: String? { didSet { if message != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    init() {
        let width = Self.size.width
        queryLine = QueryLineView(frame: NSRect(x: 0, y: 0, width: width, height: QueryLineView.height))
        list = SentenceList(width: width)
        list.view.setFrameOrigin(NSPoint(x: 0, y: QueryLineView.height))
        footer = FooterView(frame: NSRect(
            x: 0, y: Self.size.height - FooterView.height, width: width, height: FooterView.height))
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        addSubview(queryLine)
        addSubview(list.view)
        addSubview(footer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard let message else { return }
        let line = TextLine(message, Self.font, .secondaryLabelColor)
            .fitting(bounds.width - Self.margin * 2, Self.font, .secondaryLabelColor)
        let middle = list.view.frame.midY
        line.draw(x: ((bounds.width - line.width) / 2).rounded(), baseline: TextLine.baseline(middle, Self.font))
    }
}
