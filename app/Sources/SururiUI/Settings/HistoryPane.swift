import AppKit
import SururiStore

/// How much is stored, or why it cannot be read.
final class AmountStage: StageView {
    enum Content: Equatable {
        case loading
        case trouble(HistoryRules.Trouble)
        case amount(number: String, rest: String, remark: String?)
    }

    private static let numberFont = NSFont.monospacedDigitSystemFont(ofSize: 25, weight: .medium)
    private static let restFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    private static let titleFont = NSFont.systemFont(ofSize: 16.5, weight: .semibold)
    private static let first: CGFloat = 45
    private static let leading: CGFloat = 18
    private static let least: CGFloat = 84
    private static let promise = "暗号化して、この Mac の中だけに置いています。"

    var content = Content.loading {
        didSet {
            guard content != oldValue else { return }
            needsDisplay = true
            invalidateIntrinsicContentSize()
        }
    }

    /// Everything that it says.
    var text: String {
        switch content {
        case .loading: "読み込み中"
        case .trouble(let trouble): trouble.title + "。" + trouble.detail
        case .amount(let number, let rest, let remark): "\(number) \(rest)、" + (remark ?? Self.promise)
        }
    }

    override func accessibilityLabel() -> String? { "いまの量" }
    override func accessibilityValue() -> Any? { text }

    /// The small lines below the large one.
    private func lines(_ palette: Palette) -> [TextLine] {
        let text: String
        var color = palette.second
        switch content {
        case .loading: return []
        case .trouble(let trouble):
            // The name of the button stays on one line.
            text = trouble.detail.replacingOccurrences(of: "すべて…", with: "す\u{2060}べ\u{2060}て\u{2060}…")
        case .amount(_, _, let remark):
            text = remark ?? Self.promise
            if remark != nil { color = palette.correction }
        }
        return TextLine.lines(text, Form.smallFont, color, width: SettingsPane.width - SettingsPane.axis - SettingsPane.margin, limit: 8)
    }

    /// How high it is with so many small lines, if they need more than the usual height.
    private static func height(_ lines: Int) -> CGFloat { first + leading * CGFloat(lines - 1) + 21 }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: max(Self.least, Self.height(lines(.current).count)))
    }

    override func draw(_ palette: Palette) {
        let lines = lines(palette)
        // Two or three lines stand in the middle.
        let shift = isTrouble ? max(0, (Self.least - Self.height(lines.count)) / 2) : 12
        switch content {
        case .loading:
            drawName("いまの量", 27, palette)
            TextLine("読み込み中", Form.font, palette.second).draw(x: SettingsPane.axis, baseline: TextLine.baseline(27, Form.font))
        case .trouble(let trouble):
            palette.drawSymbol("exclamationmark.triangle", 21, palette.correction, right: SettingsPane.nameEnd, middle: 31 + shift)
            TextLine(trouble.title, Self.titleFont, palette.label)
                .draw(x: SettingsPane.axis, baseline: TextLine.baseline(21 + shift, Self.titleFont))
        case .amount(let number, let rest, _):
            drawName("いまの量", 27, palette)
            let line = TextLine(number, Self.numberFont, palette.label)
            let baseline = TextLine.baseline(26, Self.numberFont)
            line.draw(x: SettingsPane.axis, baseline: baseline)
            TextLine(rest, Self.restFont, palette.label).draw(x: SettingsPane.axis + line.width + 5, baseline: baseline)
        }
        for (i, line) in lines.enumerated() {
            let middle = Self.first + Self.leading * CGFloat(i) + shift
            line.draw(x: SettingsPane.axis, baseline: TextLine.baseline(middle, Form.smallFont))
        }
    }

    private var isTrouble: Bool { if case .trouble = content { true } else { false } }
}

/// What is recorded, how much of it stays, and deleting it.
final class HistoryPane: SettingsPane {
    private let preferences: Preferences
    private let store: HistoryStore
    private let environment: SettingsEnvironment

    let stage = AmountStage()
    let records = Tiles((.none, "記録する"), (.none, "記録しない"))
    let count = PopUp()
    let days = PopUp()
    let deletePeriod = Button("期間を選ぶ…")
    let deleteAll = Button("すべて…")
    let spinner = NSProgressIndicator()
    /// The deletion that is running.
    private(set) var deletion: Task<Void, Never>?

    init(_ preferences: Preferences, _ store: HistoryStore, _ environment: SettingsEnvironment) {
        self.preferences = preferences
        self.store = store
        self.environment = environment
        super.init()
    }

    override func build() -> [NSView] {
        records.onChoose = { [preferences] in preferences.recordsHistory = $0 == 0 }
        count.onChoose = { [weak self] in self?.chooseCount($0) }
        days.onChoose = { [weak self] in self?.chooseDays($0) }
        deletePeriod.onClick = { [weak self] in self?.askPeriod() }
        deleteAll.onClick = { [weak self] in self?.askEverything() }
        deleteAll.hasDestructiveAction = true
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        return [
            stage, Form.space(8),
            Form.row("確定した文", records), Form.row("残す件数", count), Form.row("残す期間", days),
            Form.row("消す", deletePeriod, deleteAll, spinner),
            Form.space(12),
        ]
    }

    override func refresh() {
        records.show(preferences.recordsHistory ? 0 : 1)
        let counts = HistoryRules.countChoices(preferences.historyCount)
        count.show(counts.map(\.title), selected: counts.firstIndex { $0.value == preferences.historyCount } ?? 0)
        let times = HistoryRules.dayChoices(preferences.historyDays)
        days.show(times.map(\.title), selected: times.firstIndex { $0.value == preferences.historyDays } ?? 0)
        stage.content = content

        let idle = deletion == nil
        // What a limit or a period deletes is known only once the history has been loaded.
        for control in [count, days, deletePeriod] as [NSControl] { control.isEnabled = idle && store.state == .ready }
        deleteAll.isEnabled = idle
        // A title with a colour of its own does not dim by itself.
        deleteAll.attributedTitle = NSAttributedString(string: deleteAll.title, attributes: [
            .foregroundColor: idle ? Palette.dynamic { $0.text(.systemRed) } : .disabledControlTextColor,
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
        ])
        if idle { spinner.stopAnimation(nil) } else { spinner.startAnimation(nil) }
    }

    private var content: AmountStage.Content {
        if let trouble = HistoryRules.trouble(store.state) { return .trouble(trouble) }
        if store.state == .loading { return .loading }
        let (number, rest) = HistoryRules.amount(count: store.count, size: store.size)
        return .amount(number: number, rest: rest, remark: HistoryRules.remark(damaged: store.damaged, hasLeftovers: store.hasLeftovers))
    }

    private func chooseCount(_ index: Int) {
        let choices = HistoryRules.countChoices(preferences.historyCount)
        guard choices.indices.contains(index) else { return }
        let limit = choices[index].value
        guard limit != preferences.historyCount else { return }
        confirm(HistoryRules.deletes(keeping: limit, of: store.count) ? .fewerRecords : nil) { [preferences] in
            preferences.historyCount = limit
        }
    }

    private func chooseDays(_ index: Int) {
        let choices = HistoryRules.dayChoices(preferences.historyDays)
        guard choices.indices.contains(index) else { return }
        let limit = choices[index].value
        guard limit != preferences.historyDays else { return }
        let deletes = HistoryRules.deletes(keepingDays: limit, oldest: store.oldest, now: environment.now())
        confirm(deletes ? .shorterTime : nil) { [preferences] in preferences.historyDays = limit }
    }

    /// Does `change` after a yes to the question, if there is one, and shows what is stored then.
    private func confirm(_ question: Question?, _ change: @escaping () -> Void) {
        let answer = { [weak self] (yes: Bool) in
            if yes { change() }
            self?.refresh()
        }
        guard let question else { return answer(true) }
        environment.prompts.ask(view.window, question, answer)
    }

    private func askEverything() {
        environment.prompts.ask(view.window, .everything) { [weak self] yes in
            guard yes, let self else { return }
            delete { [store] in try await store.deleteAll() }
        }
    }

    private func askPeriod() {
        let sheet = DeletePeriodSheet(now: environment.now(), calendar: environment.calendar)
        sheet.onDelete = { [weak self] in self?.delete($0) }
        presentAsSheet(sheet)
    }

    func delete(_ period: DeletePeriod) {
        guard let seconds = period.seconds(now: environment.now(), calendar: environment.calendar) else { return }
        delete { [store] in try await store.delete(from: seconds.lowerBound, through: seconds.upperBound) }
    }

    private func delete(_ work: @escaping @Sendable () async throws -> Void) {
        guard deletion == nil else { return }
        deletion = Task { [weak self] in
            var failed = false
            do { try await work() } catch { failed = true }
            guard let self else { return }
            deletion = nil
            refresh()
            onResize()
            if failed { environment.prompts.deletionFailed(view.window) }
        }
        refresh()
    }
}
