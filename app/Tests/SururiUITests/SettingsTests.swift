import AppKit
import SururiCore
import SururiEngine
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
    let directory = temporary.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    var history: URL { directory.appending(path: "history") }
    let keys = Keys()
    var store: HistoryStore
    var words: WordStore
    /// The file of the user dictionary.
    var file: URL { directory.appending(path: "words") }
    let pasteboard = NSPasteboard.withUniqueName()
    var running: [ListedApp] = []
    var installed: [ListedApp] = []
    var yes = true
    var supply = WaySupply.all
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
        words = WordStore(file: directory.appending(path: "words"), sealer: OpenSealer())
        words.start()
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
            calendar: tokyo, pasteboard: pasteboard, supply: { [unowned self] in supply })
    }

    func makeWindow() -> SettingsWindow {
        let method = InputMethod(
            dictionary, store, words, preferences, choices: FakeChoices(), isSecure: { false }, front: { nil })
        return SettingsWindow(method, environment: environment)
    }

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
        pasteboard.releaseGlobally()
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

/// Made up, like everything in the pictures.
private let registered = [
    UserWord(reading: "するり", text: "Sururi", kind: .word, time: now),
    UserWord(reading: "おせわ", text: "いつもお世話になっております。\n架空商事の山田です。", kind: .text, time: now),
    UserWord(reading: "めあど", text: "hanako@example.com", kind: .text, time: now),
    UserWord(reading: "じゅうしょ", text: "東京都千代田区架空町1-2-3 サンプルビル 4 階", kind: .text, time: now),
    UserWord(reading: "きさらぎ", text: "如月", kind: .word, time: now),
    UserWord(reading: "かくにん", text: "ご確認のほど、よろしくお願いいたします。", kind: .text, time: now),
    UserWord(reading: "ぶらっど", text: "Blood", kind: .word, time: now),
    UserWord(reading: "おりはらこうえん", text: "折原公園", kind: .word, time: now),
    UserWord(reading: "addr", text: "1-2-3 Example-cho, Chiyoda-ku, Tokyo", kind: .text, time: now),
]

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
        #expect(HistoryRules.amount(count: 0, size: 0) == ("0", "件、0.1 MB 未満"))
        #expect(HistoryRules.amount(count: 999, size: 49_999) == ("999", "件、0.1 MB 未満"))
        #expect(HistoryRules.amount(count: 12_480, size: 300_000) == ("12,480", "件、0.3 MB"))
        #expect(HistoryRules.amount(count: 12_480, size: 12_345_678) == ("12,480", "件、12.3 MB"))
    }

    @Test func whatIsWrong() {
        #expect(HistoryRules.trouble(.ready) == nil && HistoryRules.trouble(.loading) == nil)
        #expect(HistoryRules.remark(damaged: 0, hasLeftovers: false) == nil)
        #expect(HistoryRules.remark(damaged: 3, hasLeftovers: false) == "読めない部分が 3 か所あります。")
        #expect(HistoryRules.remark(damaged: 0, hasLeftovers: true)?.hasPrefix("消した履歴の") == true)
        #expect(HistoryRules.trouble(.unreadable)?.detail.hasPrefix("鍵かファイルが足りません") == true)
        // Opening the history is the way out of this one, and not deleting it.
        #expect(HistoryRules.trouble(.locked)?.detail.contains("「履歴を探す…」を開くと、もう一度試します") == true)
        for state in [HistoryStore.State.unreadable, .locked] {
            #expect(HistoryRules.trouble(state)?.detail.contains("いま確定した文も") == true)
        }
        #expect(HistoryRules.trouble(.failed)?.title == "履歴を読み書きできませんでした")
        #expect(HistoryRules.trouble(.taken)?.title == "別の「するり」が履歴を使っています")
    }

    /// The sentence at the top is what an app would get with these settings.
    @Test func theSampleSentence() throws {
        func sample(_ change: (inout SururiCore.Settings) -> Void) -> SampleSentence {
            var settings = SururiCore.Settings()
            change(&settings)
            return SampleSentence(dictionary, settings)
        }
        func marked(_ sample: SampleSentence) -> [String] { sample.marks.map { String(sample.text[$0]) } }
        let usual = sample { _ in }
        #expect(usual.text == "Rustで3個書いた！" && usual.space == "　" && marked(usual) == ["Rust", "3", "！"])
        let other = sample {
            $0.findsEnglish = false
            $0.width.digits = .full
            $0.width.symbols = .half
            $0.fullWidthSpace = false
        }
        #expect(other.text == "るstで３個書いた!" && other.space == " " && marked(other) == ["るst", "３", "!"])
    }

    /// It is made anew with every click, so it must not be felt.
    @Test func theSampleSentenceIsFast() {
        _ = SampleSentence(dictionary, SururiCore.Settings())
        let clock = ContinuousClock()
        let times = (0..<9).map { _ in clock.measure { _ = SampleSentence(dictionary, SururiCore.Settings()) } }.sorted()
        #expect(times[4] < .milliseconds(100))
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
        #expect(input.digits.selected == 0 && input.symbols.selected == 0 && input.english.selected == 0)
        #expect(fixture.preferences.session.findsEnglish && input.stage.sample?.text == "Rustで3個書いた！")
        input.english.tiles[1].performClick(nil)
        #expect(!fixture.preferences.findsEnglish && !fixture.preferences.session.findsEnglish)
        // The same one again changes nothing.
        input.english.tiles[1].performClick(nil)
        #expect(!fixture.preferences.findsEnglish && input.english.tiles.map(\.isOn) == [false, true])
        for row in [input.digits, input.symbols, input.space, input.suggests] { row.tiles[1].performClick(nil) }
        let preferences = fixture.preferences
        #expect(input.ways.selected == 1 && !preferences.offersWays && !preferences.session.offersWays)
        input.ways.tiles[0].performClick(nil)
        #expect(preferences.offersWays && preferences.session.offersWays)
        #expect(preferences.fullWidthDigits && !preferences.fullWidthSymbols && !preferences.fullWidthSpace)
        #expect(!preferences.suggests)
        // Nothing but a refresh, which the app does after every change, brings the sentence up to date.
        window.refresh()
        #expect(input.stage.sample == SampleSentence(dictionary, preferences.session) && input.stage.sample?.text == "るstで３個書いた!")

        preferences.fullWidthDigits = false
        preferences.suggests = true
        window.refresh()
        #expect(input.digits.selected == 0 && input.suggests.selected == 0)

        let history = open(\.history, of: window)
        history.records.tiles[1].performClick(nil)
        #expect(!preferences.recordsHistory)
        preferences.historyCount = 12_345
        preferences.historyDays = 45
        window.refresh()
        #expect(history.count.titleOfSelectedItem == "12,345 件" && history.days.titleOfSelectedItem == "45 日")
        try choose(history.count, "無制限")
        #expect(preferences.historyCount == 0 && history.count.indexOfItem(withTitle: "12,345 件") == -1)
    }

    /// It is asked each time that the window opens, because the person may have been in the System Settings.
    @Test func whatIsSaidAboutTheOtherWays() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let window = fixture.makeWindow()
        let input = open(\.input, of: window)
        let first = input.waysNote.stringValue
        #expect(first.hasPrefix("打っている途中に") && input.ways.tiles.allSatisfy { $0.isEnabled })
        var notes: Set<String> = [first]
        for (supply, words) in [(WaySupply.off, "いまは使えません"), (.english, "英語だけ"), (.absent, "macOS 26 以降")] {
            fixture.supply = supply
            window.window.becomeKey()
            try await wait { input.waysNote.stringValue.contains(words) }
            #expect(input.ways.tiles.allSatisfy { $0.isEnabled == (supply != .absent) } && notes.insert(input.waysNote.stringValue).inserted)
            // There is room for all of it.
            let content = try #require(window.window.contentView)
            #expect(content.frame.height == input.height && input.waysNote.frame.height >= input.waysNote.intrinsicContentSize.height)
        }
        input.ways.tiles[0].performClick(nil)
        #expect(!fixture.preferences.offersWays)
        fixture.supply = .all
        window.window.becomeKey()
        try await wait { input.waysNote.stringValue == first }
        #expect(input.ways.tiles.allSatisfy { $0.isEnabled })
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
        #expect(history.stage.content == .loading)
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
        #expect(history.stage.content == .amount(number: "0", rest: "件、0.1 MB 未満", remark: nil))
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
        #expect(history.stage.content == .trouble(try #require(HistoryRules.trouble(.unreadable))))
        // The reason is longer than what usually stands there, and the window makes room for it.
        #expect(history.stage.intrinsicContentSize.height > 84 && history.stage.text.contains("新しく記録を始められます"))

        history.delete(.lastHour)
        await history.deletion?.value
        #expect(fixture.failures == 1 && history.deleteAll.isEnabled)

        history.deleteAll.performClick(nil)
        await history.deletion?.value
        #expect(history.stage.content == .amount(number: "0", rest: "件、0.1 MB 未満", remark: nil) && fixture.failures == 1)
    }

    /// What VoiceOver and the keyboard find.
    @Test func tilesAreRadioButtons() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let input = open(\.input, of: fixture.makeWindow())
        let tiles = input.digits.tiles
        #expect(input.digits.accessibilityRole() == .radioGroup && input.digits.accessibilityLabel() == "数字")
        #expect(tiles.map { $0.accessibilityRole() } == [.radioButton, .radioButton])
        #expect(tiles.map { $0.accessibilityLabel() ?? $0.accessibilityTitle() } == ["半角", "全角"])
        #expect(tiles.map { $0.accessibilityValue() as? Int } == [1, 0])
        tiles[0].keyDown(with: try #require(key("\u{F703}", code: 124, .function)))
        #expect(fixture.preferences.fullWidthDigits && tiles.map { $0.accessibilityValue() as? Int } == [0, 1])
        #expect(input.stage.accessibilityValue() as? String == "打ったキー rustde3kokaita!、出る文 Rustで3個書いた！、続くスペースは全角")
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
        #expect(excluded.table.numberOfRows == 2 && !excluded.remove.isEnabled)
        #expect(excluded.addMenu().items.map(\.title) == ["チャット", "メール"])

        excluded.addMenu().performActionForItem(at: 0)
        #expect(fixture.preferences.excludedApps == ["com.apple.Passwords", "example.notes", "example.chat"])
        #expect(excluded.table.numberOfRows == 3)

        excluded.table.selectRowIndexes([1], byExtendingSelection: false)
        excluded.tableViewSelectionDidChange(Notification(name: NSTableView.selectionDidChangeNotification))
        #expect(excluded.remove.isEnabled)
        excluded.table.keyDown(with: try #require(key("\u{7f}", code: 51)))
        #expect(fixture.preferences.excludedApps == ["com.apple.Passwords", "example.chat"])
        #expect(!excluded.remove.isEnabled)

        fixture.running = []
        let empty = excluded.addMenu().items
        #expect(empty.map(\.title) == ["記録したくないアプリを開いてから押してください"] && !empty[0].isEnabled)
    }

    // MARK: The user dictionary

    /// The tab with the words of `registered`, whose readings are not in this order.
    private func openWords(_ fixture: Fixture, _ words: [UserWord] = registered) async throws -> WordsPane {
        try await wait { fixture.words.isLoaded }
        fixture.words.add(words)
        return open(\.words, of: fixture.makeWindow())
    }

    private func select(_ rows: IndexSet, in pane: WordsPane) {
        pane.table.selectRowIndexes(rows, byExtendingSelection: false)
        pane.tableViewSelectionDidChange(Notification(name: NSTableView.selectionDidChangeNotification))
    }

    @Test func theDictionaryIsInTheOrderOfItsReadings() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let pane = try await openWords(fixture)
        #expect(pane.rows.map(\.reading) == [
            "addr", "おせわ", "おりはらこうえん", "かくにん", "きさらぎ", "じゅうしょ", "するり", "ぶらっど", "めあど",
        ])
        #expect(pane.table.numberOfRows == 9 && pane.add.isEnabled && !pane.change.isEnabled && !pane.remove.isEnabled)
        select([1], in: pane)
        #expect(pane.change.isEnabled && pane.remove.isEnabled)
        select([1, 2], in: pane)
        #expect(!pane.change.isEnabled && pane.remove.isEnabled)
        let cell = pane.tableView(pane.table, viewFor: nil, row: 1)
        #expect(cell?.accessibilityValue() as? String == "定型文、おせわ、いつもお世話になっております。 ⏎ 架空商事の山田です。")
    }

    @Test func anEmptyDictionaryShowsExamples() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let pane = try await openWords(fixture, [])
        #expect(pane.rows.isEmpty && pane.table.numberOfRows == 3)
        #expect(!pane.tableView(pane.table, shouldSelectRow: 0) && !pane.remove.isEnabled)
        // They go with the first word.
        let editor = pane.editor(nil)
        editor.loadViewIfNeeded()
        editor.reading.take("きさらぎ")
        editor.text.take("如月")
        editor.finish()
        #expect(pane.rows.map(\.text) == ["如月"] && pane.table.numberOfRows == 1 && pane.table.selectedRow == 0)
        #expect(pane.tableView(pane.table, shouldSelectRow: 0))
    }

    @Test func changingAWordInTheList() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let pane = try await openWords(fixture)
        let editor = pane.editor(pane.rows[4])
        editor.loadViewIfNeeded()
        editor.reading.text = "むつき"
        editor.text.text = "睦月"
        editor.finish()
        #expect(pane.rows.count == 9 && pane.rows[7].text == "睦月" && pane.table.selectedRowIndexes == [7])
        #expect(!pane.rows.contains { $0.reading == "きさらぎ" })
    }

    @Test func deletingWordsAndTakingItBack() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let pane = try await openWords(fixture)
        let whole = pane.rows
        select([1, 4], in: pane)
        pane.table.keyDown(with: try #require(key("\u{7f}", code: 51)))
        #expect(pane.rows.count == 7 && fixture.words.words.count == 7 && pane.table.selectedRow == 1)
        #expect(pane.note.stringValue.contains("2 件") && pane.note.stringValue.contains("⌘Z"))
        pane.undo()
        #expect(pane.rows == whole && pane.table.selectedRowIndexes == [1, 4])
        pane.undo()
        #expect(pane.rows == whole)

        // The last one leaves the examples, which cannot go.
        select(IndexSet(0..<9), in: pane)
        pane.removeSelected()
        #expect(pane.rows.isEmpty && pane.table.numberOfRows == 3 && !pane.remove.isEnabled)
        pane.removeSelected()
        pane.undo()
        #expect(pane.rows == whole)
    }

    @Test func listsAreCopiedAndPasted() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let pane = try await openWords(fixture)
        let whole = pane.rows
        select([0, 1], in: pane)
        pane.table.onCopy()
        let lines = try #require(fixture.pasteboard.string(forType: .string))
        #expect(lines.hasPrefix("addr\t1-2-3 Example-cho") && lines.split(separator: "\n").count == 2)

        pane.table.onPaste()
        #expect(pane.rows == whole && pane.note.stringValue == "どれも登録してあります。")
        pane.removeSelected()
        pane.table.onPaste()
        #expect(pane.rows.map(\.text) == whole.map(\.text) && pane.table.selectedRowIndexes == [0, 1])
        #expect(pane.note.stringValue == "2 件を登録しました。")

        fixture.pasteboard.clearContents()
        fixture.pasteboard.setString("ただの文です。", forType: .string)
        pane.table.onPaste()
        #expect(pane.rows.count == 9 && pane.note.stringValue.contains("タブ"))
    }

    @Test func aListThatIsTooLongIsTakenAsFarAsItGoes() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let pane = try await openWords(fixture)
        let room = WordStore.maxCount - pane.rows.count
        fixture.pasteboard.clearContents()
        fixture.pasteboard.setString((0...room).map { "ことば\t言葉\($0)\n" }.joined(), forType: .string)
        pane.table.onPaste()
        #expect(pane.rows.count == WordStore.maxCount)
        #expect(pane.note.stringValue == "\(room) 件を登録しました。10000 件が上限です。")
        pane.table.onPaste()
        #expect(pane.rows.count == WordStore.maxCount && pane.note.stringValue == "10000 件が上限です。")
    }

    @Test func aDictionaryThatCannotBeRead() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try Data("これは辞書ではありません".utf8).write(to: fixture.file)
        let words = WordStore(file: fixture.file, sealer: OpenSealer())
        fixture.words = words
        words.start()
        try await wait { words.state != .loading }
        let pane = open(\.words, of: fixture.makeWindow())
        #expect(words.state == .unreadable && !pane.startAnew.isHidden && pane.add.isHidden && pane.table.numberOfRows == 0)
        fixture.yes = false
        pane.startAnew.performClick(nil)
        #expect(fixture.asked == [.newWords] && words.state == .unreadable && FileManager.default.fileExists(atPath: fixture.file.path))
        fixture.yes = true
        pane.startAnew.performClick(nil)
        #expect(words.state == .ready && pane.startAnew.isHidden && !pane.add.isHidden && pane.table.numberOfRows == 3)
    }

    @Test func aDictionaryThatCouldNotBeReadIsTriedAgain() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try await wait { fixture.words.isLoaded }
        fixture.words.add(registered)
        await fixture.words.close()
        let file = try Data(contentsOf: fixture.file)
        try Data("これは辞書ではありません".utf8).write(to: fixture.file)
        let words = WordStore(file: fixture.file, sealer: OpenSealer())
        fixture.words = words
        words.start()
        try await wait { words.state != .loading }
        let pane = open(\.words, of: fixture.makeWindow())
        #expect(words.state == .unreadable && pane.rows.isEmpty)
        try file.write(to: fixture.file)
        pane.viewWillAppear()
        try await wait { words.state != .loading }
        pane.refresh()
        #expect(words.state == .ready && pane.rows.count == registered.count && pane.startAnew.isHidden && !pane.add.isHidden)
    }

    @Test func theDictionaryShowsWhatAnotherProcessHasRegistered() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let pane = try await openWords(fixture)
        await fixture.words.close()
        let other = WordStore(file: fixture.file, sealer: OpenSealer())
        other.start()
        try await wait { other.isLoaded }
        #expect(other.add([UserWord(reading: "みなづき", text: "水無月", kind: .word, time: now)]) == 1)
        await other.close()
        let count = pane.rows.count
        pane.viewWillAppear()
        try await wait { fixture.words.words.count == count + 1 }
        pane.refresh()
        #expect(pane.rows.count == count + 1 && pane.rows.contains { $0.text == "水無月" })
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
        for pane in [settings.tabs.history, open(\.excluded, of: settings), settings.tabs.words, settings.tabs.input] as [SettingsPane] {
            settings.tabs.selectedTabViewItemIndex = settings.tabs.tabViewItems.firstIndex { $0.viewController === pane }!
            let content = window.contentRect(forFrameRect: window.frame)
            #expect(window.title == pane.title && window.frame.maxY == top)
            #expect(content.width == 540 && content.height == pane.height)
            // An input method must not be its own client.
            let fields = views(in: pane.view).compactMap { $0 as? NSTextField }
            #expect(!fields.contains { $0.isEditable || $0.isSelectable })
        }
        #expect(!window.isVisible)
        for (part, title) in [(SettingsPart.words, "辞書"), (.excluded, "記録しないアプリ"), (.input, "入力"), (.history, "履歴")] {
            settings.select(part)
            #expect(window.title == title)
        }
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

        try await wait { fixture.words.isLoaded }
        for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            let settings = fixture.makeWindow()
            settings.window.appearance = NSAppearance(named: look)
            _ = open(\.words, of: settings)
            try draw(settings.window, "settings-words-empty-\(name)")
        }
        fixture.words.add(registered)
        for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            let settings = fixture.makeWindow()
            settings.window.appearance = NSAppearance(named: look)
            let words = open(\.words, of: settings)
            words.table.selectRowIndexes([2], byExtendingSelection: false)
            try draw(settings.window, "settings-words-\(name)")
            for (word, start, title) in [(nil, "", "new"), (registered[1], "", "text"), (registered[0], "", "word")] {
                let editor = WordEditor(settings.tabs.words.method, changing: word, text: start)
                editor.loadViewIfNeeded()
                try picture(
                    editor.view, size: editor.view.fittingSize, look: look, name: "settings-word-\(title)-\(name)",
                    ground: .windowBackgroundColor)
            }

            let input = open(\.input, of: settings)
            for (supply, state) in [(WaySupply.off, "-off"), (.english, "-english"), (.absent, "-absent"), (.all, "")] {
                let before = input.waysNote.stringValue
                fixture.supply = supply
                input.look()
                try await wait { input.waysNote.stringValue != before }
                try draw(settings.window, "settings-input\(state)-\(name)")
            }
            let history = open(\.history, of: settings)
            history.stage.content = .amount(number: "12,480", rest: "件、0.3 MB", remark: nil)
            try draw(settings.window, "settings-history-\(name)")
            _ = open(\.excluded, of: settings)
            settings.tabs.excluded.table.selectRowIndexes([2], byExtendingSelection: false)
            try draw(settings.window, "settings-excluded-\(name)")

            let sheet = DeletePeriodSheet(now: Date(timeIntervalSince1970: Double(now)), calendar: tokyo)
            sheet.loadViewIfNeeded()
            try picture(sheet.view, size: sheet.view.fittingSize, look: look, name: "settings-period-\(name)", ground: .windowBackgroundColor)
            try choose(sheet.choice, "日付を選ぶ")
            try picture(sheet.view, size: sheet.view.fittingSize, look: look, name: "settings-period-dates-\(name)", ground: .windowBackgroundColor)
        }

        for id in fixture.keys.ids() { fixture.keys.remove(id) }
        fixture.store = HistoryStore(directory: fixture.history, keys: fixture.keys, seed: [], now: { now })
        await fixture.store.flush()
        for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            let settings = fixture.makeWindow()
            settings.window.appearance = NSAppearance(named: look)
            let history = open(\.history, of: settings)
            for (state, word) in [(HistoryStore.State.unreadable, "unreadable"), (.locked, "locked"), (.failed, "failed"), (.taken, "taken")] {
                history.stage.content = .trouble(try #require(HistoryRules.trouble(state)))
                settings.tabs.fit()
                try draw(settings.window, "settings-\(word)-\(name)")
            }
        }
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
