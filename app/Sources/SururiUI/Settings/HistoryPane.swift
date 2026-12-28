import AppKit
import SururiStore

/// What is recorded, how much of it stays, and deleting it.
final class HistoryPane: SettingsPane {
    private let preferences: Preferences
    private let store: HistoryStore
    private let environment: SettingsEnvironment

    let records = Switch()
    let count = PopUp()
    let days = PopUp()
    let amount = NSTextField(labelWithString: "")
    let deletePeriod = Button("期間を選ぶ…")
    let deleteAll = Button("すべて…")
    let spinner = NSProgressIndicator()
    let trouble = note("")
    /// The deletion that is running.
    private(set) var deletion: Task<Void, Never>?

    init(_ preferences: Preferences, _ store: HistoryStore, _ environment: SettingsEnvironment) {
        self.preferences = preferences
        self.store = store
        self.environment = environment
        super.init()
    }

    override func build() -> [NSView] {
        records.onChange = { [preferences] in preferences.recordsHistory = $0 }
        count.onChoose = { [weak self] in self?.chooseCount($0) }
        days.onChoose = { [weak self] in self?.chooseDays($0) }
        deletePeriod.onClick = { [weak self] in self?.askPeriod() }
        deleteAll.onClick = { [weak self] in self?.askEverything() }
        deleteAll.hasDestructiveAction = true
        amount.textColor = .secondaryLabelColor
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        return [
            FormBox([
                FormBox.row("確定した文を記録する", records),
                FormBox.row("残す件数", count),
                FormBox.row("残す期間", days),
                FormBox.row("いまの量", amount),
                FormBox.row("削除", spinner, deletePeriod, deleteAll),
            ]),
            trouble,
        ]
    }

    override func refresh() {
        records.show(preferences.recordsHistory)
        let counts = HistoryRules.countChoices(preferences.historyCount)
        count.show(counts.map(\.title), selected: counts.firstIndex { $0.value == preferences.historyCount } ?? 0)
        let times = HistoryRules.dayChoices(preferences.historyDays)
        days.show(times.map(\.title), selected: times.firstIndex { $0.value == preferences.historyDays } ?? 0)
        amount.stringValue = HistoryRules.amount(count: store.count, size: store.size, loading: store.state == .loading)

        let idle = deletion == nil
        // What a limit or a period deletes is known only once the history has been loaded.
        for control in [count, days, deletePeriod] as [NSControl] { control.isEnabled = idle && store.state == .ready }
        deleteAll.isEnabled = idle
        // A title with a colour of its own does not dim by itself.
        deleteAll.attributedTitle = NSAttributedString(string: deleteAll.title, attributes: [
            .foregroundColor: idle ? NSColor.systemRed : .disabledControlTextColor,
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
        ])
        if idle { spinner.stopAnimation(nil) } else { spinner.startAnimation(nil) }

        let text = HistoryRules.trouble(store.state, damaged: store.damaged, hasLeftovers: store.hasLeftovers)
        // The name of the button stays on one line.
        trouble.stringValue = text?.replacingOccurrences(of: "すべて…", with: "す\u{2060}べ\u{2060}て\u{2060}…") ?? ""
        trouble.isHidden = text == nil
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
