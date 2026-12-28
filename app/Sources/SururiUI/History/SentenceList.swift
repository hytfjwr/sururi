import AppKit
import SururiStore

/// One row: the sentence with its finds, and the date.
final class SentenceCell: NSView {
    struct Content {
        var text: String
        var marks: [Range<String.Index>]
        var date: String
        var isSelected: Bool
    }

    private static let dateFont = NSFont.systemFont(ofSize: 11)
    private static let inset: CGFloat = 8
    private static let margin: CGFloat = 20
    private static let dateGap: CGFloat = 16

    var content: Content? {
        didSet {
            toolTip = content?.text
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { true }

    override func isAccessibilityElement() -> Bool { content != nil }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { content.map { "\($0.text)、\($0.date)" } }
    override func isAccessibilitySelected() -> Bool { content?.isSelected == true }

    override func draw(_ dirtyRect: NSRect) {
        guard let content else { return }
        if content.isSelected {
            // The active colour, although the app is not active.
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: Self.inset, dy: 1), xRadius: 7, yRadius: 7).fill()
        }
        let selected = NSColor.alternateSelectedControlTextColor
        let color = content.isSelected ? selected : .labelColor
        let faint = content.isSelected ? selected.withAlphaComponent(0.8) : .secondaryLabelColor
        let mark = content.isSelected ? selected : Contrast.text(.controlAccentColor)
        let baseline = TextLine.baseline(bounds.midY, RowText.font)

        let date = TextLine(content.date, Self.dateFont, faint)
        let dateStart = bounds.width - Self.margin - date.width
        date.draw(x: dateStart, baseline: baseline)

        let room = dateStart - Self.dateGap - Self.margin
        let text = RowText(content.text, marks: content.marks, width: room)
        TextLine(text.styled(color, mark: mark, content.isSelected ? RowText.selectedMarkFont : RowText.markFont))
            .fitting(room, RowText.font, color)
            .draw(x: Self.margin, baseline: baseline)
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
    static let rowHeight: CGFloat = 30
    static let rows = 10

    let view = NSScrollView()
    private let table: NSTableView
    /// Every cell that was made, to empty them.
    private var cells: [SentenceCell] = []
    private var sentences: [Sentence] = []
    private var selection: Int?
    private var revision = -1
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
    }

    private func update(_ row: Int) {
        guard row < sentences.count, let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? SentenceCell
        else { return }
        fill(cell, row)
    }

    private func fill(_ cell: SentenceCell, _ row: Int) {
        let sentence = sentences[row]
        cell.content = .init(
            text: sentence.text, marks: sentence.marks, date: date(sentence),
            isSelected: row == selection)
    }

    /// When it was written, as the row says it.
    func date(_ sentence: Sentence) -> String {
        DateText.string(Date(timeIntervalSince1970: TimeInterval(sentence.time)), now: now(), calendar: calendar)
    }

    @objc private func scrolled() {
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
