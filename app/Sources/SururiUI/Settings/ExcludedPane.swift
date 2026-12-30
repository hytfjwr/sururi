import AppKit

/// Says what the list is for.
private final class ExcludedStage: StageView {
    private static let text = "ここにあるアプリで確定した文は、履歴に残しません。"
    override func accessibilityValue() -> Any? { Self.text }
    override func draw(_ palette: Palette) {
        TextLine(Self.text, Form.font, palette.label).draw(x: ExcludedPane.text, baseline: TextLine.baseline(bounds.midY, Form.font))
    }
}

/// A row with the band when it is selected.
class BandRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        Palette.current.drawBand(NSRect(x: 0, y: 0, width: bounds.width - 10, height: bounds.height))
    }

    // The band is light, so the text on it stays as it is.
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override var isSelected: Bool { didSet { for cell in subviews { cell.needsDisplay = true } } }
}

private final class ExcludedRow: BandRow {
    override var isSelected: Bool {
        didSet {
            for case let cell as NSTableCellView in subviews { ExcludedPane.style(cell, isSelected) }
        }
    }
}

/// The apps in which nothing is recorded.
final class ExcludedPane: SettingsPane, NSTableViewDataSource, NSTableViewDelegate {
    private let preferences: Preferences
    private let apps: AppList
    fileprivate static let text: CGFloat = 70
    private static let icon: CGFloat = 22
    private static let row: CGFloat = 34
    let table = DeletableTable()
    let add = Button("アプリを追加")
    let remove = Button("外す")
    private(set) var rows: [ListedApp] = []
    private var shown: [String]?

    init(_ preferences: Preferences, _ apps: AppList) {
        self.preferences = preferences
        self.apps = apps
        super.init()
    }

    override func build() -> [NSView] {
        table.addTableColumn(NSTableColumn(identifier: .init("app")))
        table.headerView = nil
        table.rowHeight = Self.row
        table.intercellSpacing = .zero
        table.style = .plain
        table.backgroundColor = .clear
        // It would take the keys through an input method, which is this app.
        table.allowsTypeSelect = false
        table.dataSource = self
        table.delegate = self
        table.onDelete = { [weak self] in self?.removeSelected() }
        table.setAccessibilityLabel("記録しないアプリ")

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.heightAnchor.constraint(equalToConstant: Self.row * 5.5).isActive = true

        add.onClick = { [weak self] in
            guard let self else { return }
            addMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: add.isFlipped ? add.bounds.maxY + 4 : -4), in: add)
        }
        remove.onClick = { [weak self] in self?.removeSelected() }
        let hint = Form.note("開いているアプリから選びます", width: 200)
        let bar = NSStackView()
        bar.addView(add, in: .leading)
        bar.addView(remove, in: .leading)
        bar.addView(hint, in: .trailing)
        bar.spacing = 10
        bar.edgeInsets = NSEdgeInsets(top: 0, left: Self.margin, bottom: 0, right: Self.margin)
        bar.heightAnchor.constraint(equalToConstant: 46).isActive = true
        let line = NSBox()
        line.boxType = .separator

        return [ExcludedStage(height: 52), scroll, line, bar]
    }

    override func refresh() {
        // The history asks for this too, each time that something is recorded.
        let excluded = preferences.excludedApps
        guard excluded != shown else { return }
        shown = excluded
        let selected = rows.indices.contains(table.selectedRow) ? rows[table.selectedRow].id : nil
        rows = excluded.map(apps.app)
        table.reloadData()
        if let row = rows.firstIndex(where: { $0.id == selected }) {
            table.selectRowIndexes([row], byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
        updateButtons()
    }

    private func updateButtons() { remove.isEnabled = table.selectedRow >= 0 }

    /// The running apps that can be added.
    func addMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for app in apps.addable(to: preferences.excludedApps) {
            let item = NSMenuItem(title: app.name, action: #selector(picked), keyEquivalent: "")
            item.target = self
            item.representedObject = app.id
            item.image = Self.sized(app.icon, 16)
            menu.addItem(item)
        }
        if menu.items.isEmpty {
            menu.addItem(withTitle: "記録したくないアプリを開いてから押してください", action: nil, keyEquivalent: "").isEnabled = false
        }
        return menu
    }

    @objc private func picked(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        exclude(id)
    }

    private func exclude(_ id: String) {
        guard !preferences.excludedApps.contains(id) else { return }
        preferences.excludedApps.append(id)
        refresh()
    }

    func removeSelected() {
        guard rows.indices.contains(table.selectedRow) else { return }
        let id = rows[table.selectedRow].id
        preferences.excludedApps.removeAll { $0 == id }
        refresh()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let app = rows[row]
        let cell = NSTableCellView()
        let icon = NSImageView(image: Self.sized(app.icon, Self.icon))
        let name = NSTextField(labelWithString: app.name)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cell.imageView = icon
        cell.textField = name
        Self.style(cell, row == tableView.selectedRow)
        for view in [icon, name] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
            view.centerYAnchor.constraint(equalTo: cell.centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: cell.leadingAnchor, constant: 46),
            icon.widthAnchor.constraint(equalToConstant: Self.icon),
            icon.heightAnchor.constraint(equalToConstant: Self.icon),
            name.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.text),
            name.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -Self.margin),
        ])
        return cell
    }

    fileprivate static func style(_ cell: NSTableCellView, _ isSelected: Bool) {
        cell.textField?.font = .systemFont(ofSize: 14, weight: isSelected ? .semibold : .regular)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { ExcludedRow() }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    /// A copy, since icons are shared.
    private static func sized(_ icon: NSImage, _ side: CGFloat) -> NSImage {
        let copy = icon.copy() as! NSImage
        copy.size = NSSize(width: side, height: side)
        return copy
    }
}

/// A table whose rows go with the Delete key.
class DeletableTable: NSTableView {
    var onDelete: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .delete, .backspace, .deleteForward: onDelete()
        default: super.keyDown(with: event)
        }
    }
}
