import AppKit

/// The apps in which nothing is recorded.
final class ExcludedPane: SettingsPane, NSTableViewDataSource, NSTableViewDelegate {
    private let preferences: Preferences
    private let apps: AppList
    let table = DeletableTable()
    let buttons = NSSegmentedControl()
    private(set) var rows: [ListedApp] = []

    init(_ preferences: Preferences, _ apps: AppList) {
        self.preferences = preferences
        self.apps = apps
        super.init()
    }

    override func build() -> [NSView] {
        table.addTableColumn(NSTableColumn(identifier: .init("app")))
        table.headerView = nil
        table.rowHeight = 28
        table.style = .inset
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
        scroll.heightAnchor.constraint(equalToConstant: 196).isActive = true

        buttons.segmentCount = 2
        buttons.trackingMode = .momentary
        for (i, (image, label)) in [(NSImage.addTemplateName, "追加"), (NSImage.removeTemplateName, "外す")].enumerated() {
            let image = NSImage(named: image)
            image?.accessibilityDescription = label
            buttons.setImage(image, forSegment: i)
            buttons.setWidth(30, forSegment: i)
        }
        buttons.target = self
        buttons.action = #selector(pressed)
        let bar = NSStackView(views: [buttons])
        bar.alignment = .centerY
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        bar.heightAnchor.constraint(equalToConstant: 36).isActive = true

        return [
            FormBox([scroll, bar]),
            note("ここにあるアプリで確定した文は、履歴に残しません。追加するには、そのアプリを開いてから + を押します。"),
        ]
    }

    override func refresh() {
        let selected = rows.indices.contains(table.selectedRow) ? rows[table.selectedRow].id : nil
        rows = preferences.excludedApps.map(apps.app)
        table.reloadData()
        if let row = rows.firstIndex(where: { $0.id == selected }) {
            table.selectRowIndexes([row], byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
        updateButtons()
    }

    private func updateButtons() {
        buttons.setEnabled(table.selectedRow >= 0, forSegment: 1)
    }

    @objc private func pressed() {
        if buttons.selectedSegment == 0 {
            let below = buttons.isFlipped ? buttons.bounds.maxY + 4 : -4
            addMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: below), in: buttons)
        } else {
            removeSelected()
        }
    }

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
        add(id)
    }

    func add(_ id: String) {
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
        let icon = NSImageView(image: Self.sized(app.icon, 20))
        let name = NSTextField(labelWithString: app.name)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cell.imageView = icon
        cell.textField = name
        for view in [icon, name] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
            view.centerYAnchor.constraint(equalTo: cell.centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            icon.widthAnchor.constraint(equalToConstant: 20),
            icon.heightAnchor.constraint(equalToConstant: 20),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            name.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
        ])
        return cell
    }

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
final class DeletableTable: NSTableView {
    var onDelete: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .delete, .backspace, .deleteForward: onDelete()
        default: super.keyDown(with: event)
        }
    }
}
