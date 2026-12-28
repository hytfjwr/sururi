import AppKit
import SururiCore
import Synchronization
import Testing
@testable import SururiStore
@testable import SururiUI

private let now: UInt32 = 1_800_000_000

private final class Keys: KeyKeeper {
    private let stored = Mutex<[DataKey]>([])

    func keys() -> [DataKey] { stored.withLock { $0 } }
    func ids() -> [[UInt8]] { keys().map(\.id) }
    func create() -> DataKey {
        let key = DataKey.random()
        stored.withLock { $0.append(key) }
        return key
    }
    func remove(_ id: [UInt8]) { stored.withLock { $0.removeAll { $0.id == id } } }
}

/// Settings on preferences and a history of their own, with the sheets answered by the test.
@MainActor
private final class Fixture {
    let suite: String
    let preferences: Preferences
    let directory = FileManager.default.temporaryDirectory.appending(
        path: "sururi-settings-\(UUID().uuidString)", directoryHint: .isDirectory)
    var history: URL { directory.appending(path: "history") }
    let keys = Keys()
    var store: HistoryStore
    var running: [ListedApp] = []
    var installed: [ListedApp] = []
    var yes = true
    private(set) var asked: [Question] = []
    private(set) var failures = 0

    init() throws {
        _ = NSApplication.shared
        // A path as the name keeps the file in the directory that is removed.
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        suite = directory.appending(path: "defaults").path
        let defaults = try #require(UserDefaults(suiteName: suite))
        preferences = Preferences(defaults)
        store = HistoryStore(directory: directory.appending(path: "history"), keys: keys, seed: Array("かいぎ会議".utf8), now: { now })
    }

    var environment: SettingsEnvironment {
        SettingsEnvironment(
            apps: AppList(
                running: { [unowned self] in running },
                installed: { [unowned self] id in installed.first { $0.id == id } }),
            prompts: Prompts(
                ask: { [unowned self] _, question, answer in
                    asked.append(question)
                    answer(yes)
                },
                deletionFailed: { [unowned self] _ in failures += 1 }),
            now: { Date(timeIntervalSince1970: Double(now)) },
            calendar: tokyo)
    }

    func makeWindow() -> SettingsWindow { SettingsWindow(preferences, store, environment: environment) }

    /// The next start of the app on the same files, before it has read them.
    func restart() {
        store = HistoryStore(directory: history, keys: keys, seed: Array("かいぎ会議".utf8), now: { now })
    }

    /// Records made-up sentences as if typed at `time`.
    func record(_ sentences: [String], at time: UInt32) async {
        let session = Session(dictionary: dictionary) { time }
        for sentence in sentences {
            for key in SururiUITests.keys(sentence) + [KeyPress(.space), KeyPress(.enter)] {
                store.add(session.handle(key).rows)
            }
        }
        await store.flush()
    }

    func remove() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
}

private let tokyo: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
    tokyo.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
}

private func seconds(_ date: Date) -> UInt32 { UInt32(date.timeIntervalSince1970) }

private func app(_ id: String, _ name: String, _ icon: NSImage = NSImage(size: NSSize(width: 32, height: 32))) -> ListedApp {
    ListedApp(id: id, name: name, icon: icon)
}

private let sentences = ["kaiginosiryouwookurimasu", "kaigisituwoyoyakusimasita"]

/// Opens a tab, which builds it.
@MainActor
private func open<Pane: SettingsPane>(_ pane: KeyPath<SettingsTabs, Pane>, of window: SettingsWindow) -> Pane {
    let pane = window.tabs[keyPath: pane]
    window.tabs.selectedTabViewItemIndex = window.tabs.tabViewItems.firstIndex { $0.viewController === pane }!
    pane.loadViewIfNeeded()
    return pane
}

@MainActor
private func choose(_ popUp: PopUp, _ title: String) throws {
    let index = popUp.indexOfItem(withTitle: title)
    try #require(popUp.isEnabled && index >= 0)
    popUp.menu?.performActionForItem(at: index)
}

@MainActor
private func views(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }

@MainActor @Suite struct SettingsTests {
    @Test func limitsForTheStore() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        #expect(fixture.preferences.limits == HistoryStore.Limits(count: nil, seconds: nil))
        fixture.preferences.historyCount = 100_000
        fixture.preferences.historyDays = 30
        #expect(fixture.preferences.limits == HistoryStore.Limits(count: 100_000, seconds: 2_592_000))
    }

    @Test func choicesOfLimits() {
        #expect(HistoryRules.countChoices(100_000).map(\.title) == ["無制限", "1 万件", "10 万件", "50 万件", "100 万件"])
        #expect(HistoryRules.dayChoices(90).map(\.title) == ["無期限", "1 か月", "3 か月", "6 か月", "1 年", "3 年"])
        #expect(HistoryRules.countChoices(12_345).last == LimitChoice(title: "12,345 件", value: 12_345))
        #expect(HistoryRules.countChoices(12_345).count == 6)
        #expect(HistoryRules.dayChoices(45).last == LimitChoice(title: "45 日", value: 45))
    }

    @Test func amountOfHistory() {
        #expect(HistoryRules.amount(count: 0, size: 0, loading: false) == "0 件 / 0.1 MB 未満")
        #expect(HistoryRules.amount(count: 999, size: 49_999, loading: false) == "999 件 / 0.1 MB 未満")
        #expect(HistoryRules.amount(count: 12_480, size: 300_000, loading: false) == "12,480 件 / 0.3 MB")
        #expect(HistoryRules.amount(count: 12_480, size: 12_345_678, loading: false) == "12,480 件 / 12.3 MB")
        #expect(HistoryRules.amount(count: 0, size: 0, loading: true) == "読み込み中")
    }

    @Test func whatIsWrong() {
        #expect(HistoryRules.trouble(.ready, damaged: 0) == nil)
        #expect(HistoryRules.trouble(.loading, damaged: 0) == nil)
        #expect(HistoryRules.trouble(.ready, damaged: 3) == "読めない部分が 3 か所あります。")
        #expect(HistoryRules.trouble(.unreadable, damaged: 3)?.hasPrefix("鍵かファイルが足りず") == true)
        // Opening the history is the way out of this one, and not deleting it.
        #expect(HistoryRules.trouble(.locked, damaged: 0)?.contains("「履歴を探す…」を開くと、もう一度試します") == true)
        for state in [HistoryStore.State.unreadable, .locked] {
            #expect(HistoryRules.trouble(state, damaged: 0)?.contains("いま確定した文も") == true)
        }
        #expect(HistoryRules.trouble(.failed, damaged: 0)?.hasPrefix("履歴を読み書きできませんでした。") == true)
        #expect(HistoryRules.trouble(.taken, damaged: 0)?.hasPrefix("別に動いている「するり」") == true)
        #expect(HistoryRules.trouble(.ready, damaged: 0, hasLeftovers: true)?.hasPrefix("消した履歴の") == true)
    }

    @Test func whetherALimitDeletes() {
        #expect(HistoryRules.deletes(keeping: 10, of: 11))
        #expect(!HistoryRules.deletes(keeping: 10, of: 10))
        #expect(!HistoryRules.deletes(keeping: 10, of: 9))
        #expect(!HistoryRules.deletes(keeping: 0, of: 9))

        let time = Date(timeIntervalSince1970: Double(now))
        #expect(HistoryRules.deletes(keepingDays: 30, oldest: now - 30 * 86400 - 1, now: time))
        #expect(!HistoryRules.deletes(keepingDays: 30, oldest: now - 30 * 86400, now: time))
        #expect(!HistoryRules.deletes(keepingDays: 30, oldest: now - 86400, now: time))
        #expect(!HistoryRules.deletes(keepingDays: 30, oldest: nil, now: time))
        #expect(!HistoryRules.deletes(keepingDays: 0, oldest: 0, now: time))
    }

    @Test func periodsInSeconds() {
        let at = date(2027, 3, 2, 10, 30, 15)
        let end = seconds(at)
        func range(_ period: DeletePeriod) -> ClosedRange<UInt32>? { period.seconds(now: at, calendar: tokyo) }
        #expect(range(.lastHour) == end - 3600...end)
        #expect(range(.today) == seconds(date(2027, 3, 2))...end)
        #expect(range(.lastWeek) == seconds(date(2027, 2, 23, 10, 30, 15))...end)
        #expect(range(.lastMonth) == seconds(date(2027, 1, 31, 10, 30, 15))...end)
        #expect(
            range(.days(from: date(2027, 1, 30, 23, 0), through: date(2027, 2, 2, 1, 0)))
                == seconds(date(2027, 1, 30))...seconds(date(2027, 2, 2, 23, 59, 59)))
        // One day, whatever the times of day are.
        #expect(
            range(.days(from: date(2027, 2, 2, 20, 0), through: date(2027, 2, 2, 8, 0)))
                == seconds(date(2027, 2, 2))...seconds(date(2027, 2, 2, 23, 59, 59)))
        #expect(range(.days(from: date(2027, 2, 3), through: date(2027, 2, 2))) == nil)
        // Before and across the start of the count, and behind its end.
        #expect(range(.days(from: date(1969, 1, 1), through: date(1969, 12, 31))) == 0...0)
        #expect(range(.days(from: date(1960, 1, 1), through: date(1970, 1, 2))) == 0...seconds(date(1970, 1, 2, 23, 59, 59)))
        #expect(range(.days(from: date(2027, 2, 2), through: date(2200, 1, 1))) == seconds(date(2027, 2, 2))...UInt32.max)
        #expect(range(.days(from: date(2150, 1, 1), through: date(2200, 1, 1))) == UInt32.max...UInt32.max)
    }

    @Test func theSheetForAPeriod() throws {
        _ = NSApplication.shared
        let sheet = DeletePeriodSheet(now: date(2027, 3, 2, 10), calendar: tokyo)
        sheet.loadViewIfNeeded()
        #expect(sheet.period == .lastHour)
        #expect(!sheet.from.isEnabled && !sheet.through.isEnabled && sheet.confirm.isEnabled)
        #expect(sheet.confirm.keyEquivalent == "" && sheet.cancel.keyEquivalent == "\u{1b}")
        try choose(sheet.choice, "日付を選ぶ")
        #expect(sheet.from.isEnabled && sheet.through.isEnabled && sheet.confirm.isEnabled)
        sheet.from.dateValue = date(2027, 3, 3)
        sheet.update()
        #expect(!sheet.confirm.isEnabled)
        try choose(sheet.choice, "今日")
        #expect(sheet.period == .today && sheet.confirm.isEnabled && !sheet.from.isEnabled)
    }

    @Test func returnDoesNotDelete() {
        _ = NSApplication.shared
        for question in [Question.fewerRecords, .shorterTime, .everything] {
            let alert = Prompts.alert(question)
            alert.layout()
            #expect(alert.buttons.map(\.title) == [question.confirm, "キャンセル"])
            #expect(alert.buttons.map(\.keyEquivalent) == ["", "\u{1b}"])
            #expect(alert.buttons[0].hasDestructiveAction)
        }
    }

    /// AppKit refuses to end a process that has a sheet open, unless the sheet allows it.
    @Test func noSheetKeepsTheProcessFromEnding() throws {
        _ = NSApplication.shared
        #expect(!Prompts.alert(.everything).window.preventsApplicationTerminationWhenModal)
        let sheet = DeletePeriodSheet(now: date(2027, 3, 2, 10), calendar: tokyo)
        let window = NSWindow(contentViewController: sheet)
        #expect(window.preventsApplicationTerminationWhenModal)
        sheet.viewDidAppear()
        #expect(!window.preventsApplicationTerminationWhenModal)
    }

    @Test func controlsWriteAndShowPreferences() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        await fixture.store.flush()
        let window = fixture.makeWindow()
        let input = open(\.input, of: window)
        #expect(input.digits.titleOfSelectedItem == "半角" && input.symbols.titleOfSelectedItem == "全角")
        #expect(input.english.state == .on && fixture.preferences.session.findsEnglish)
        input.english.performClick(nil)
        #expect(!fixture.preferences.findsEnglish && !fixture.preferences.session.findsEnglish)
        try choose(input.digits, "全角")
        try choose(input.symbols, "半角")
        try choose(input.space, "半角")
        input.suggests.performClick(nil)
        let preferences = fixture.preferences
        #expect(preferences.fullWidthDigits && !preferences.fullWidthSymbols && !preferences.fullWidthSpace)
        #expect(!preferences.suggests)

        preferences.fullWidthDigits = false
        preferences.suggests = true
        window.refresh()
        #expect(input.digits.titleOfSelectedItem == "半角" && input.suggests.state == .on)

        let history = open(\.history, of: window)
        history.records.performClick(nil)
        #expect(!preferences.recordsHistory)
        preferences.historyCount = 12_345
        preferences.historyDays = 45
        window.refresh()
        #expect(history.count.titleOfSelectedItem == "12,345 件" && history.days.titleOfSelectedItem == "45 日")
        try choose(history.count, "無制限")
        #expect(preferences.historyCount == 0 && history.count.indexOfItem(withTitle: "12,345 件") == -1)
    }

    @Test func aLimitThatDeletesIsAskedFirst() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        await fixture.record(sentences, at: now - 100 * 86400)
        let window = fixture.makeWindow()
        let history = open(\.history, of: window)
        fixture.preferences.historyCount = 0

        fixture.yes = false
        try choose(history.days, "1 か月")
        #expect(fixture.asked == [.shorterTime])
        #expect(fixture.preferences.historyDays == 0 && history.days.titleOfSelectedItem == "無期限")

        fixture.yes = true
        try choose(history.days, "1 か月")
        #expect(fixture.preferences.historyDays == 30 && history.days.titleOfSelectedItem == "1 か月")

        // Nothing would go: no question.
        try choose(history.days, "1 年")
        try choose(history.count, "1 万件")
        #expect(fixture.asked.count == 2 && fixture.preferences.historyDays == 365)
        #expect(fixture.preferences.historyCount == 10_000)
    }

    @Test func limitsWaitUntilItIsKnownWhatTheyDelete() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        await fixture.record(sentences, at: now - 100 * 86400)
        fixture.restart()
        var window = fixture.makeWindow()
        var history = open(\.history, of: window)
        #expect(history.amount.stringValue == "読み込み中")
        #expect(!history.count.isEnabled && !history.days.isEnabled && !history.deletePeriod.isEnabled)
        #expect(history.deleteAll.isEnabled)

        await fixture.store.flush()
        window.refresh()
        #expect(history.count.isEnabled && history.days.isEnabled && history.deletePeriod.isEnabled)
        fixture.yes = false
        try choose(history.days, "1 か月")
        #expect(fixture.asked == [.shorterTime])

        // A history that cannot be read can only be deleted as a whole.
        for id in fixture.keys.ids() { fixture.keys.remove(id) }
        fixture.restart()
        await fixture.store.flush()
        window = fixture.makeWindow()
        history = open(\.history, of: window)
        #expect(!history.count.isEnabled && !history.days.isEnabled && !history.deletePeriod.isEnabled)
        #expect(history.deleteAll.isEnabled)
    }

    @Test func aLowerCountIsNotWrittenWhenCancelled() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        // More than the smallest choice.
        let session = Session(dictionary: dictionary) { now }
        var rows: [UInt8] = []
        for key in keys(sentences[0]) + [KeyPress(.space), KeyPress(.enter)] { rows += session.handle(key).rows }
        let each = try HistoryRows.count(rows)
        fixture.store.add(Array([[UInt8]](repeating: rows, count: 10_000 / each + 1).joined()))
        await fixture.store.flush()
        let history = open(\.history, of: fixture.makeWindow())

        fixture.yes = false
        try choose(history.count, "1 万件")
        #expect(fixture.asked == [.fewerRecords])
        #expect(fixture.preferences.historyCount == 0 && history.count.titleOfSelectedItem == "無制限")
    }

    @Test func deletingEverything() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        await fixture.record(sentences, at: now - 60)
        let history = open(\.history, of: fixture.makeWindow())
        #expect(fixture.store.count > 0)

        fixture.yes = false
        history.deleteAll.performClick(nil)
        #expect(fixture.asked == [.everything] && history.deletion == nil)

        fixture.yes = true
        history.deleteAll.performClick(nil)
        let deletion = try #require(history.deletion)
        #expect(!history.deleteAll.isEnabled && !history.deletePeriod.isEnabled)
        #expect(!history.count.isEnabled && !history.days.isEnabled)
        await deletion.value
        #expect(fixture.store.count == 0 && fixture.failures == 0)
        #expect(history.deleteAll.isEnabled && history.count.isEnabled && history.deletion == nil)
        #expect(history.amount.stringValue == "0 件 / 0.1 MB 未満")
    }

    @Test func deletingAPeriod() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        await fixture.record([sentences[0]], at: now - 2 * 86400)
        let older = fixture.store.count
        await fixture.record([sentences[1]], at: now - 60)
        let history = open(\.history, of: fixture.makeWindow())

        history.delete(.lastHour)
        await history.deletion?.value
        #expect(fixture.store.count == older && fixture.failures == 0)
    }

    @Test func aDeletionThatFailsSaysSo() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        await fixture.record(sentences, at: now - 60)
        for id in fixture.keys.ids() { fixture.keys.remove(id) }
        fixture.store = HistoryStore(directory: fixture.history, keys: fixture.keys, seed: [], now: { now })
        await fixture.store.flush()
        let history = open(\.history, of: fixture.makeWindow())
        #expect(!history.trouble.isHidden && history.trouble.stringValue.hasPrefix("鍵かファイルが足りず"))

        history.delete(.lastHour)
        await history.deletion?.value
        #expect(fixture.failures == 1 && history.deleteAll.isEnabled)

        history.deleteAll.performClick(nil)
        await history.deletion?.value
        #expect(history.trouble.isHidden && fixture.failures == 1)
    }

    @Test func excludedApps() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        fixture.preferences.excludedApps = ["com.apple.Passwords", "example.notes"]
        fixture.installed = [app("example.notes", "メモ帳")]
        fixture.running = [
            app("example.mail", "メール"), app("example.notes", "メモ帳"), app("example.chat", "チャット"),
            app("example.chat", "チャット"),
        ]
        let excluded = open(\.excluded, of: fixture.makeWindow())
        #expect(excluded.rows.map(\.name) == ["パスワード", "メモ帳"])
        #expect(excluded.table.numberOfRows == 2 && !excluded.buttons.isEnabled(forSegment: 1))
        #expect(excluded.addMenu().items.map(\.title) == ["チャット", "メール"])

        excluded.addMenu().performActionForItem(at: 0)
        #expect(fixture.preferences.excludedApps == ["com.apple.Passwords", "example.notes", "example.chat"])
        #expect(excluded.table.numberOfRows == 3)

        excluded.table.selectRowIndexes([1], byExtendingSelection: false)
        excluded.tableViewSelectionDidChange(Notification(name: NSTableView.selectionDidChangeNotification))
        #expect(excluded.buttons.isEnabled(forSegment: 1))
        excluded.table.keyDown(with: try #require(key("\u{7f}", code: 51)))
        #expect(fixture.preferences.excludedApps == ["com.apple.Passwords", "example.chat"])
        #expect(!excluded.buttons.isEnabled(forSegment: 1))

        fixture.running = []
        let empty = excluded.addMenu().items
        #expect(empty.map(\.title) == ["記録したくないアプリを開いてから押してください"] && !empty[0].isEnabled)
    }

    @Test func namesOfAppsThatAreNotInstalled() {
        let apps = AppList(running: { [] }, installed: { _ in nil })
        let names = [
            "com.1password.1password", "com.agilebits.onepassword7", "com.apple.keychainaccess", "com.apple.Passwords",
            "example.unknown",
        ].map { apps.app($0).name }
        #expect(names == ["1Password", "1Password 7", "キーチェーンアクセス", "パスワード", "example.unknown"])
    }

    @Test func theWindowFollowsItsTab() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let settings = fixture.makeWindow()
        let window = settings.window
        #expect(window.title == "入力" && window.toolbarStyle == .preference && !window.isReleasedWhenClosed)
        #expect(window.styleMask == [.titled, .closable, .miniaturizable])
        #expect(!settings.tabs.history.isViewLoaded && !settings.tabs.excluded.isViewLoaded)
        #expect(settings.tabs.tabViewItems.allSatisfy { $0.image != nil })

        let top = window.frame.maxY
        for pane in [settings.tabs.history, open(\.excluded, of: settings), settings.tabs.input] as [SettingsPane] {
            settings.tabs.selectedTabViewItemIndex = settings.tabs.tabViewItems.firstIndex { $0.viewController === pane }!
            let content = window.contentRect(forFrameRect: window.frame)
            #expect(window.title == pane.title && window.frame.maxY == top)
            #expect(content.width == 460 && content.height == pane.height)
            // An input method must not be its own client.
            let fields = views(in: pane.view).compactMap { $0 as? NSTextField }
            #expect(!fields.contains { $0.isEditable || $0.isSelectable })
        }
        #expect(!window.isVisible)
    }

    @Test func escapeAndCommandWClose() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let settings = fixture.makeWindow()
        var closed = 0
        settings.onClose = { closed += 1 }
        settings.window.cancelOperation(nil)
        #expect(closed == 1)
        #expect(settings.window.performKeyEquivalent(with: try #require(key("w", code: 13, .command))))
        #expect(closed == 2)
    }

    private func key(_ characters: String, code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
    }

    /// Draws every tab and the sheet into build/ui, to be looked at.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SURURI_PICTURES"] != nil))
    func pictures() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        await fixture.record(sentences, at: now - 60)
        fixture.preferences.excludedApps = ["com.1password.1password", "com.apple.keychainaccess", "example.notes"]
        let symbols = ["key.fill", "lock.fill", "note.text"]
        let names = ["1Password", "キーチェーンアクセス", "架空のメモ帳"]
        fixture.installed = fixture.preferences.excludedApps.enumerated().map { i, id in
            app(id, names[i], NSImage(systemSymbolName: symbols[i], accessibilityDescription: nil)!)
        }

        for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            let settings = fixture.makeWindow()
            settings.window.appearance = NSAppearance(named: look)
            _ = open(\.input, of: settings)
            try draw(settings.window, "settings-input-\(name)")
            let history = open(\.history, of: settings)
            history.amount.stringValue = "12,480 件 / 0.3 MB"
            try draw(settings.window, "settings-history-\(name)")
            _ = open(\.excluded, of: settings)
            settings.tabs.excluded.table.selectRowIndexes([2], byExtendingSelection: false)
            try draw(settings.window, "settings-excluded-\(name)")

            let sheet = DeletePeriodSheet(now: Date(timeIntervalSince1970: Double(now)), calendar: tokyo)
            sheet.loadViewIfNeeded()
            try picture(sheet.view, size: sheet.view.fittingSize, look: look, name: "settings-period-\(name)")
            try choose(sheet.choice, "日付を選ぶ")
            try picture(sheet.view, size: sheet.view.fittingSize, look: look, name: "settings-period-dates-\(name)")
        }

        for id in fixture.keys.ids() { fixture.keys.remove(id) }
        fixture.store = HistoryStore(directory: fixture.history, keys: fixture.keys, seed: [], now: { now })
        await fixture.store.flush()
        let settings = fixture.makeWindow()
        settings.window.appearance = NSAppearance(named: .aqua)
        _ = open(\.history, of: settings)
        try draw(settings.window, "settings-unreadable-light")
    }

    /// The window with its title bar and toolbar, without putting it on the screen.
    private func draw(_ window: NSWindow, _ name: String) throws {
        window.layoutIfNeeded()
        let view = try #require(window.contentView?.superview)
        let image = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 2, pixelsHigh: Int(view.bounds.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
            bitsPerPixel: 0))
        image.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: image)
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../build/ui").standardizedFileURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(image.representation(using: .png, properties: [:])).write(to: folder.appending(path: name + ".png"))
    }
}
