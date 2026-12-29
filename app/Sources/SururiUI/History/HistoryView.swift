import AppKit

/// What the history search window shows: the query, the list, the selected sentence as a whole and the
/// footer. Below the query everything stands on two lines from top to bottom: the times end at the first,
/// and the sentences start at the second. The query starts at the left edge with its magnifier, over the
/// days. The size never changes.
final class HistoryView: NSView {
    static let margin: CGFloat = 22
    static let columnEnd: CGFloat = 136
    static let axis: CGFloat = 152
    static let radius: CGFloat = 14
    private static let gap: CGFloat = 6
    private static let quiet = DetailView.height + FooterView.height
    static let size = NSSize(
        width: 620, height: QueryLineView.height + SentenceList.rowHeight * CGFloat(SentenceList.rows) + gap + quiet)
    private static let titleFont = NSFont.systemFont(ofSize: 16.5, weight: .semibold)
    private static let font = NSFont.systemFont(ofSize: 13)

    let queryLine: QueryLineView
    let list: SentenceList
    let detail: DetailView
    let footer: FooterView
    /// What stands in place of an empty list.
    var message: HistoryModel.Message? { didSet { if message != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    init() {
        let (width, height) = (Self.size.width, Self.size.height)
        queryLine = QueryLineView(frame: NSRect(x: 0, y: 0, width: width, height: QueryLineView.height))
        list = SentenceList(width: width)
        list.view.setFrameOrigin(NSPoint(x: 0, y: QueryLineView.height))
        detail = DetailView(frame: NSRect(x: 0, y: height - Self.quiet, width: width, height: DetailView.height))
        footer = FooterView(frame: NSRect(x: 0, y: height - FooterView.height, width: width, height: FooterView.height))
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        for part in [queryLine, list.view, detail, footer] { addSubview(part) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let palette = self.palette
        palette.drawWindow(bounds, radius: Self.radius) {
            guard message == nil else { return }
            let top = detail.frame.minY
            palette.quiet.setFill()
            NSRect(x: 0, y: top, width: bounds.width, height: bounds.height - top).fill(using: .sourceOver)
            palette.drawLine(0, bounds.width, y: top)
        }
        if let message {
            draw(message, palette)
            palette.drawLine(Self.margin, bounds.width - Self.margin, y: footer.frame.minY)
        }
        palette.drawRim(bounds, radius: Self.radius)
    }

    private func draw(_ message: HistoryModel.Message, _ palette: Palette) {
        let room = bounds.width - Self.axis - Self.margin
        // In the middle of the list, a bit above it if there are two lines.
        let middle = list.view.frame.midY
        TextLine(message.title, Self.titleFont, palette.label)
            .fitting(room, Self.titleFont, palette.label, cut: .middle)
            .draw(x: Self.axis, baseline: TextLine.baseline(middle - 12, Self.titleFont))
        guard let detail = message.detail else { return }
        TextLine(detail, Self.font, palette.second)
            .draw(x: Self.axis, baseline: TextLine.baseline(middle + 14, Self.font))
    }
}
