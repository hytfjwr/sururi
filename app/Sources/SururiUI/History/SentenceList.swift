import AppKit
import SururiStore

/// One row: the day if it is a new one, the time, and the sentence with its finds.
final class SentenceCell: NSView {
    struct Content {
        var text: String
        var marks: [Range<String.Index>]
        var date: DateText
        /// The first of its day, or the first in sight.
        var showsDay: Bool
        /// A line parts it from the day above.
        var hasLine: Bool
        var isSelected: Bool
    }

    private static let dayFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    private static let clockFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    /// How far before the right edge the band and the text end.
    private static let band: CGFloat = 10
    private static let trailing: CGFloat = 24

    var content: Content? {
        didSet {
            toolTip = content?.text
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { true }

    override func isAccessibilityElement() -> Bool { content != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { content.map { "\($0.text)、\($0.date.spoken)" } }
    override func isAccessibilitySelected() -> Bool { content?.isSelected == true }

    override func draw(_ dirtyRect: NSRect) {
        guard let content else { return }
        let palette = Palette.current
        if content.hasLine { palette.drawLine(HistoryView.margin, bounds.width - HistoryView.margin, y: 0) }
        if content.isSelected { palette.drawBand(NSRect(x: 0, y: 0, width: bounds.width - Self.band, height: bounds.height)) }
        let baseline = TextLine.baseline(bounds.midY, RowText.font)
        Self.draw(content.date, day: content.showsDay ? content.date.day : nil, palette, baseline)

        let room = bounds.width - HistoryView.axis - Self.trailing
        let text = RowText(content.text, marks: content.marks, width: room)
        TextLine(text.styled(palette.label, mark: palette.accent))
            .fitting(room, RowText.font, palette.label)
            .draw(x: HistoryView.axis, baseline: baseline)
    }

    /// The columns on the left of the sentence.
    static func draw(_ date: DateText, day: String?, _ palette: Palette, _ baseline: CGFloat) {
        if let day { TextLine(day, dayFont, palette.label).draw(x: HistoryView.margin, baseline: baseline) }
        let clock = TextLine(date.clock, clockFont, palette.second)
        clock.draw(x: HistoryView.columnEnd - clock.width, baseline: baseline)
    }
}

/// A table that keeps the keys and its own selection out of it: a click only says which row it was.
private final class ClickTable: NSTableView {
    var onClick: (_ row: Int, _ count: Int) -> Void = { _, _ in }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row >= 0 { onClick(row, event.clickCount) }
    }
}

/// The found sentences in a table.
@MainActor
final class SentenceList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    static let rowHeight: CGFloat = 28
    static let rows = 10

    let view = NSScrollView()
    private let table: NSTableView
    /// Every cell that was made, to empty them.
    private var cells: [SentenceCell] = []
    private var sentences: [Sentence] = []
    private var selection: Int?
    private var revision = -1
    /// The first row in sight. It says its day, although the row that began the day is not to be seen.
    private var top = 0
    /// Reloading and scrolling to the selection move the view too, which is not the person scrolling.
    private var isShowing = false

    var onClick: (_ row: Int, _ count: Int) -> Void = { _, _ in }
    /// Called with the last row in sight after the person has scrolled.
    var onScroll: (Int) -> Void = { _ in }
    var now: () -> Date = { Date() }
    var calendar = Calendar(identifier: .gregorian)

    init(width: CGFloat) {
        let table = ClickTable()
        self.table = table
        super.init()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("sentence"))
        column.width = width
        table.addTableColumn(column)
        table.headerView = nil
        table.setAccessibilityLabel("見つかった文")
        table.style = .plain
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self
        table.onClick = { [weak self] in self?.onClick($0, $1) }

        view.frame = NSRect(x: 0, y: 0, width: width, height: Self.rowHeight * CGFloat(Self.rows))
        view.drawsBackground = false
        view.hasVerticalScroller = true
        view.autohidesScrollers = true
        view.scrollerStyle = .overlay
        view.documentView = table
        view.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: view.contentView)
    }

    func show(_ sentences: [Sentence], revision: Int, selection: Int?, scrolls: Bool) {
        isShowing = true
        defer { isShowing = false }
        let before = self.selection
        self.selection = selection
        if revision != self.revision {
            self.revision = revision
            self.sentences = sentences
            if sentences.isEmpty { cells.forEach { $0.content = nil } }
            table.reloadData()
        } else {
            for row in [before, selection] { if let row { update(row) } }
        }
        if scrolls, let selection { table.scrollRowToVisible(selection) }
        updateTop()
    }

    private func update(_ row: Int) {
        guard row < sentences.count, let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? SentenceCell
        else { return }
        fill(cell, row)
    }

    private func fill(_ cell: SentenceCell, _ row: Int) {
        let sentence = sentences[row]
        let date = date(sentence)
        let isNewDay = row == 0 || self.date(sentences[row - 1]).day != date.day
        cell.content = .init(
            text: sentence.text, marks: sentence.marks, date: date, showsDay: isNewDay || row == top,
            hasLine: isNewDay && row > 0 && row != top, isSelected: row == selection)
    }

    /// When it was written.
    func date(_ sentence: Sentence) -> DateText {
        DateText(Date(timeIntervalSince1970: TimeInterval(sentence.time)), now: now(), calendar: calendar)
    }

    private func updateTop() {
        // A row that is less than half in sight does not count.
        let new = max(0, Int((view.contentView.bounds.minY / Self.rowHeight).rounded()))
        guard new != top else { return }
        let before = top
        top = new
        for row in [before, new] { update(row) }
    }

    @objc private func scrolled() {
        updateTop()
        let visible = table.rows(in: view.contentView.bounds)
        if !isShowing, visible.length > 0 { onScroll(NSMaxRange(visible) - 1) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { sentences.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("cell")
        let cell: SentenceCell
        if let reused = tableView.makeView(withIdentifier: identifier, owner: nil) as? SentenceCell {
            cell = reused
        } else {
            cell = SentenceCell()
            cell.identifier = identifier
            cells.append(cell)
        }
        fill(cell, row)
        return cell
    }
}
