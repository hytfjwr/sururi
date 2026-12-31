import AppKit
import SururiEngine
import SururiStore

/// Says what the list is for, or what is wrong with it.
private final class WordsStage: StageView {
    var text = "" { didSet { if text != oldValue { needsDisplay = true } } }
    var isTrouble = false { didSet { if isTrouble != oldValue { needsDisplay = true } } }

    override func accessibilityValue() -> Any? { text }

    override func draw(_ palette: Palette) {
        if isTrouble {
            palette.drawSymbol("exclamationmark.triangle", 17, palette.correction, right: SettingsPane.nameEnd, middle: bounds.midY)
        }
        let lines = TextLine.lines(
            text, Form.font, palette.label, width: SettingsPane.width - SettingsPane.axis - SettingsPane.margin, limit: 2)
        for (i, line) in lines.enumerated() {
            let middle = bounds.midY + 18 * (CGFloat(i) - CGFloat(lines.count - 1) / 2)
            line.draw(x: SettingsPane.axis, baseline: TextLine.baseline(middle, Form.font))
        }
    }
}

/// The reading on the left of the axis, and what it stands for on the right of it.
private final class WordCell: NSView {
    private static let font = NSFont.systemFont(ofSize: 14)
    private static let chosenFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
    private static let gap: CGFloat = 12

    private let word: UserWord
    private let isExample: Bool

    init(_ word: UserWord, isExample: Bool) {
        self.word = word
        self.isExample = isExample
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { [label, word.reading, line].compactMap { $0 }.joined(separator: "、") }

    private var label: String? { isExample ? "例" : word.kind == .text ? "定型文" : nil }
    private var line: String { word.text.prefix(200).inOneLine }

    override func draw(_ dirtyRect: NSRect) {
        let palette = Palette.current
        let isSelected = (superview as? NSTableRowView)?.isSelected == true
        let middle = bounds.midY
        let reading = TextLine(word.reading, Form.font, palette.second)
            .fitting(SettingsPane.nameEnd - SettingsPane.margin, Form.font, palette.second)
        reading.draw(x: SettingsPane.nameEnd - reading.width, baseline: TextLine.baseline(middle, Form.font))

        var right = bounds.width - SettingsPane.margin
        if let label {
            let mark = TextLine(label, Form.smallFont, palette.second)
            mark.draw(x: right - mark.width, baseline: TextLine.baseline(middle, Form.smallFont))
            right -= mark.width + Self.gap
        }
        let font = isSelected ? Self.chosenFont : Self.font
        let color = isExample ? palette.second : palette.label
        TextLine(line, font, color).fitting(right - SettingsPane.axis, font, color)
            .draw(x: SettingsPane.axis, baseline: TextLine.baseline(middle, font))
    }
}

/// The words and texts that the person has registered.
final class WordsPane: SettingsPane, NSTableViewDataSource, NSTableViewDelegate {
    private static let row: CGFloat = 32
    private static let hint = "コピーした一覧は、⌘V でまとめて登録できます。"
    /// What the list shows as long as there is nothing in it.
    private static let examples = [
        ("めあど", "hanako@example.com"), ("おせわ", "いつもお世話になっております。"), ("するり", "Sururi"),
    ].map { UserWord(reading: $0.0, text: $0.1, kind: .text, time: 0) }

    let method: InputMethod
    private let environment: SettingsEnvironment
    private var words: WordStore { method.words }
    private let stage = WordsStage(height: 52)
    let table = WordTable()
    let add = Button("追加…")
    let change = Button("編集…")
    let remove = Button("消す")
    let startAnew = Button("新しく始める…")
    let note = Form.note("", width: 300)
    /// In the order of their readings.
    private(set) var rows: [UserWord] = []
    private var shown: (table: UserTable, isLoaded: Bool)?
    /// The words that have been deleted last, until something else happens.
    private var deleted: [UserWord] = []

    init(_ method: InputMethod, _ environment: SettingsEnvironment) {
        self.method = method
        self.environment = environment
        super.init()
    }

    override func build() -> [NSView] {
        table.addTableColumn(NSTableColumn(identifier: .init("word")))
        table.headerView = nil
        table.rowHeight = Self.row
        table.intercellSpacing = .zero
        table.style = .plain
        table.backgroundColor = .clear
        table.allowsMultipleSelection = true
        // It would take the keys through an input method, which is this app.
        table.allowsTypeSelect = false
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(open)
        table.onDelete = { [weak self] in self?.removeSelected() }
        table.onOpen = { [weak self] in self?.open() }
        table.onCopy = { [weak self] in self?.copySelected() }
        table.onPaste = { [weak self] in self?.paste() }
        table.onUndo = { [weak self] in self?.undo() }
        table.setAccessibilityLabel("登録したことば")

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.heightAnchor.constraint(equalToConstant: Self.row * 7.5).isActive = true

        add.onClick = { [weak self] in self?.edit(nil) }
        change.onClick = { [weak self] in self?.open() }
        remove.onClick = { [weak self] in self?.removeSelected() }
        startAnew.onClick = { [weak self] in self?.askToStartAnew() }
        note.alignment = .right
        let bar = NSStackView()
        for button in [add, change, remove, startAnew] { bar.addView(button, in: .leading) }
        bar.addView(note, in: .trailing)
        bar.spacing = 10
        bar.edgeInsets = NSEdgeInsets(top: 0, left: Self.margin, bottom: 0, right: Self.margin)
        bar.heightAnchor.constraint(equalToConstant: 52).isActive = true
        let line = NSBox()
        line.boxType = .separator
        return [stage, scroll, line, bar]
    }

    /// What kept the file from being read may have passed, and another process may have changed it.
    override func viewWillAppear() {
        super.viewWillAppear()
        if words.state == .unreadable { words.start() } else { words.refresh() }
    }

    override func refresh() {
        // The history asks for this too, each time that something is recorded.
        if shown?.table !== words.table || shown?.isLoaded != words.isLoaded {
            shown = (words.table, words.isLoaded)
            let selected = Set(selectedWords)
            rows = words.words.sorted { ($0.reading, $1.time, $0.text) < ($1.reading, $0.time, $1.text) }
            table.reloadData()
            select(selected)
        }
        stage.isTrouble = words.state == .unreadable || words.state == .failed
        stage.text = switch words.state {
        case .unreadable: "辞書のファイルを読めません。新しく始めるまで、そのまま残します。"
        case .failed: "保存できませんでした。次に変えたときに、もう一度保存します。"
        case .loading, .ready: "よみを打つと候補に出る、自分のことばと定型文です。"
        }
        startAnew.isHidden = words.state != .unreadable
        for button in [add, change, remove] { button.isHidden = words.state == .unreadable }
        updateButtons()
    }

    private var isEmpty: Bool { rows.isEmpty && words.isLoaded }

    private var selectedWords: [UserWord] { table.selectedRowIndexes.filter(rows.indices.contains).map { rows[$0] } }

    private func select(_ words: Set<UserWord>) {
        let found = IndexSet(rows.indices.filter { words.contains(rows[$0]) })
        table.selectRowIndexes(found, byExtendingSelection: false)
        if let first = found.first { table.scrollRowToVisible(first) }
    }

    private func updateButtons() {
        let count = selectedWords.count
        add.isEnabled = words.isLoaded
        change.isEnabled = count == 1
        remove.isEnabled = count > 0
        if words.state == .unreadable { note.stringValue = "" } else if note.stringValue.isEmpty { note.stringValue = Self.hint }
    }

    private func say(_ text: String) { note.stringValue = text }

    // MARK: What the buttons do

    /// Opens the sheet for a word, or for a new one.
    private func edit(_ word: UserWord?) {
        guard words.isLoaded, presentedViewControllers?.isEmpty != false else { return }
        presentAsSheet(editor(word))
    }

    func editor(_ word: UserWord?) -> WordEditor {
        let sheet = WordEditor(method, changing: word)
        sheet.onDone = { [weak self] in self?.done([$0]) }
        return sheet
    }

    /// Shows what has just been registered.
    private func done(_ words: [UserWord], _ news: String = hint) {
        refresh()
        deleted = []
        say(news)
        select(Set(words))
    }

    @objc private func open() {
        if let word = selectedWords.first, selectedWords.count == 1 { edit(word) }
    }

    func removeSelected() {
        let gone = selectedWords
        guard !gone.isEmpty else { return }
        let next = table.selectedRowIndexes.first ?? 0
        words.remove(Set(gone))
        deleted = gone
        refresh()
        say(gone.count == 1 ? "消しました。⌘Z で戻せます。" : "\(gone.count) 件を消しました。⌘Z で戻せます。")
        // So that the next one can go with the same key.
        if !rows.isEmpty { table.selectRowIndexes([min(next, rows.count - 1)], byExtendingSelection: false) }
    }

    func undo() {
        guard !deleted.isEmpty else { return }
        words.add(deleted)
        done(deleted)
    }

    private func copySelected() {
        let chosen = selectedWords
        guard !chosen.isEmpty else { return }
        environment.pasteboard.clearContents()
        environment.pasteboard.setString(WordLines.write(chosen), forType: .string)
        say("\(chosen.count) 件をコピーしました。")
    }

    private func paste() {
        guard words.isLoaded, let text = environment.pasteboard.string(forType: .string) else { return }
        let new = WordLines.read(text, time: InputMethod.now)
        let count = words.add(new)
        // The rest of a long list may have been left out, or be there already.
        let limit = words.words.count >= WordStore.maxCount && count < new.count ? "\(WordStore.maxCount) 件が上限です。" : ""
        guard count == 0 else { return done(new, "\(count) 件を登録しました。" + limit) }
        say(new.isEmpty ? "よみとことばをタブで区切った一覧を、コピーしてください。" : limit.isEmpty ? "どれも登録してあります。" : limit)
    }

    private func askToStartAnew() {
        environment.prompts.ask(view.window, .newWords) { [weak self] yes in
            guard yes, let self else { return }
            words.startAnew()
            refresh()
        }
    }

    // MARK: The list

    func numberOfRows(in tableView: NSTableView) -> Int { isEmpty ? Self.examples.count : rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        isEmpty ? WordCell(Self.examples[row], isExample: true) : WordCell(rows[row], isExample: false)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { BandRow() }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { !isEmpty }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }
}

/// A list of words that takes the usual keys, which there is no menu to do.
final class WordTable: DeletableTable {
    var onOpen: () -> Void = {}
    var onCopy: () -> Void = {}
    var onPaste: () -> Void = {}
    var onUndo: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .carriageReturn, .enter: onOpen()
        default: super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags == .command, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers {
        case "c": onCopy()
        case "v": onPaste()
        case "z": onUndo()
        case "a": selectAll(nil)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}
