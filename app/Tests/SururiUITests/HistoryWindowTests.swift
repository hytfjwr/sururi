import AppKit
import SururiCore
import Synchronization
import Testing
@testable import SururiStore
@testable import SururiUI

private final class HistoryKeys: KeyKeeper {
    struct State {
        var keys: [DataKey] = []
        var isLost = false
        var failsKeys = false
        var failsCreate = false
    }
    struct Failure: Error {}

    let state = Mutex(State())

    func keys() throws -> [DataKey] {
        try state.withLock {
            if $0.failsKeys { throw Failure() }
            return $0.isLost ? [] : $0.keys
        }
    }
    func ids() throws -> [[UInt8]] { state.withLock { $0.keys.map(\.id) } }

    func create() throws -> DataKey {
        try state.withLock {
            if $0.failsCreate { throw Failure() }
            let key = DataKey.random()
            $0.keys.append(key)
            return key
        }
    }

    func remove(_ id: [UInt8]) throws { state.withLock { $0.keys.removeAll { $0.id == id } } }
}

/// A made-up sentence of the history, a record a word.
private struct Written {
    var words: [(reading: String, text: String)]
    var time: UInt32

    var text: String { words.map(\.text).joined() }

    var rows: [UInt8] {
        words.enumerated().flatMap { i, word in
            let codes = Kana.encode(word.reading) ?? []
            var r: [UInt8] = []
            r.appendU16(14 + codes.count + word.text.utf8.count)
            r += [i > 0 ? 1 : 0, 1]
            r.appendU32(time)
            r += [UInt8(codes.count), UInt8(codes.count)]
            r.appendU16(word.text.utf8.count)
            r.appendU16(word.text.utf8.count)
            return r + codes + Array(word.text.utf8)
        }
    }
}

/// 2026-12-28 15:00 in Tokyo, a Monday.
private let now = Date(timeIntervalSince1970: 1_798_437_600)

private var tokyo: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    return calendar
}

private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    tokyo.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

/// The words are split by `|`, in the reading and in the text alike.
private func written(_ readings: String, _ texts: String, _ date: Date) -> Written {
    let words = zip(readings.split(separator: "|"), texts.split(separator: "|")).map { (String($0), String($1)) }
    return Written(words: words, time: UInt32(date.timeIntervalSince1970))
}

/// Oldest first, as they were written.
private let meetings = [
    written("らいしゅうの|かいぎ|に|さんかできますか", "来週の|会議|に|参加できますか", at(2025, 12, 11)),
    written("てんきがよいので|さんぽします", "天気がよいので|散歩します", at(2026, 12, 18)),
    written("かいぎ|の|ぎじろくを|きょうゆうします", "会議|の|議事録を|共有します", at(2026, 12, 18, 18)),
    written("かいぎ|しつを|よやくしました", "会議|室を|予約しました", at(2026, 12, 23)),
    written("あしたの|かいぎ|は|おんらいんで|おねがいします", "明日の|会議|は|オンラインで|お願いします", at(2026, 12, 24)),
    written("かいぎ|の|じかんを|へんこうしたいです", "会議|の|時間を|変更したいです", at(2026, 12, 26, 10, 32)),
    written("かいぎ|の|しりょうを|おくります", "会議|の|資料を|送ります", at(2026, 12, 27, 14, 5)),
]

/// `count` sentences, the one with the highest number the newest.
private func numbered(_ count: Int) -> [Written] {
    (0..<count).map { Written(words: [("てんき", "天気\($0)番")], time: 1_790_000_000 + UInt32($0)) }
}

/// A store in a directory of its own with a window on it that is never put on the screen.
@MainActor
private final class Search {
    let directory = FileManager.default.temporaryDirectory.appending(
        path: "sururi-ui-test-\(UUID().uuidString)", directoryHint: .isDirectory)
    let keys = HistoryKeys()
    private let pasteboardName = NSPasteboard.Name("sururi-test-\(UUID().uuidString)")
    var pasteboard: NSPasteboard { NSPasteboard(name: pasteboardName) }
    private(set) var store: HistoryStore!
    private(set) var window: HistoryWindow!
    /// What the window has called, in order.
    private(set) var calls: [String] = []
    var isVoiceOverOn = false
    /// What VoiceOver was told.
    var said: [String] = []

    var model: HistoryModel { window.model }
    var texts: [String] { model.sentences.map(\.text) }

    init(_ sentences: [Written] = meetings) async {
        await start()
        store.add(sentences.flatMap(\.rows))
        await store.flush()
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
        NSPasteboard(name: pasteboardName).releaseGlobally()
    }

    /// A new store on the same files, and a window on it.
    func start() async {
        let time = UInt32(now.timeIntervalSince1970)
        store = HistoryStore(directory: directory, keys: keys, seed: Array("かいぎ会議資料".utf8), now: { time })
        await store.flush()
        window = HistoryWindow(store, dictionary, pasteboard: pasteboard, speaker: Speaker(
            isOn: { [unowned self] in isVoiceOverOn }, say: { [unowned self] in said.append($0) }))
        window.view.list.now = { now }
        window.view.list.calendar = tokyo
        window.onClose = { [unowned self] in calls.append("close") }
        window.onPaste = { [unowned self] in calls.append("paste " + $0) }
    }

    func settle() async {
        await model.deletion?.value
        await model.searching?.value
    }

    func open() async {
        window.open()
        await settle()
    }

    private func send(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [], plain: String? = nil) throws {
        let event = try keyEvent(characters, code: code, flags, plain: plain)
        if flags.contains(.command) {
            #expect(window.panel.performKeyEquivalent(with: event))
        } else {
            window.panel.keyDown(with: event)
        }
    }

    func type(_ text: String) throws {
        for c in text { try send(String(c), c == " " ? 49 : 0) }
    }

    func enter() throws { try send("\r", 36) }
    func escape() throws { try send("\u{1B}", 53) }
    func backspace() throws { try send("\u{7F}", 51) }
    func up() throws { try send("\u{F700}", 126, .function) }
    func down() throws { try send("\u{F701}", 125, .function) }
    func pageUp() throws { try send("\u{F72C}", 116, .function) }
    func pageDown() throws { try send("\u{F72D}", 121, .function) }
    func control(_ c: String) throws { try send(c, 0, .control, plain: c) }
    func command(_ c: String) throws { try send(c, 0, .command) }
    func commandBackspace() throws { try send("\u{7F}", 51, .command) }
    func commandUp() throws { try send("\u{F700}", 126, [.command, .function, .numericPad]) }
    func commandDown() throws { try send("\u{F701}", 125, [.command, .function, .numericPad]) }
}

@MainActor @Suite struct HistoryWindowTests {
    @Test func newestFirstAndTypingNarrows() async throws {
        let search = await Search()
        await search.open()
        #expect(search.texts == meetings.reversed().map(\.text) && search.model.selection == 0)
        #expect(search.model.message == nil)
        try search.type("kaigi")
        await search.settle()
        #expect(search.texts.count == 6 && search.texts.allSatisfy { $0.contains("会議") })
        #expect(search.window.view.queryLine.content == .init(shown: "かいぎ", cursor: 3, query: "kaigi"))
        #expect(search.window.view.queryLine.content.keys == "kaigi")
        try search.type(" siryou")
        await search.settle()
        #expect(search.texts == ["会議の資料を送ります"])
    }

    @Test func onlyTheNewestQueryIsApplied() async throws {
        let search = await Search()
        await search.open()
        let before = search.model.revision
        var tasks: [Task<Void, Never>] = []
        for key in ["s", "a", "n"] {
            try search.type(key)
            tasks.append(try #require(search.model.searching))
        }
        // The old list stays until the answer.
        #expect(search.texts.count == meetings.count)
        for task in tasks { await task.value }
        #expect(search.model.revision == before + 1)
        #expect(search.texts == ["来週の会議に参加できますか", "天気がよいので散歩します"].reversed())
    }

    @Test func selection() async throws {
        let search = await Search(numbered(30))
        await search.open()
        try search.up()
        #expect(search.model.selection == 0)
        try search.down()
        try search.control("n")
        #expect(search.model.selection == 2)
        try search.control("p")
        try search.pageDown()
        #expect(search.model.selection == 10)
        for _ in 0..<5 { try search.pageDown() }
        try search.down()
        #expect(search.model.selection == 29)
        try search.pageUp()
        #expect(search.model.selection == 20)
        try search.commandUp()
        #expect(search.model.selection == 0)
        try search.commandDown()
        #expect(search.model.selection == 29)
        try search.type("tenki")
        await search.settle()
        #expect(search.model.selection == 0)
        // Moving the cursor searches nothing anew.
        try search.down()
        let revision = search.model.revision
        try search.control("b")
        await search.settle()
        #expect(search.model.selection == 1 && search.model.revision == revision)
    }

    @Test func moreIsLoadedNearTheEnd() async throws {
        let search = await Search(numbered(450))
        await search.open()
        #expect(search.texts.count == 200)
        search.model.select(150)
        await search.settle()
        #expect(search.texts.count == 200)
        search.model.select(180)
        await search.settle()
        #expect(search.texts.count == 400 && search.model.selection == 180 && search.texts[180] == "天気269番")
        search.model.reached(390)
        await search.settle()
        #expect(search.texts.count == 450 && search.model.selection == 180)
        // A new query starts small again.
        try search.type("tenki")
        await search.settle()
        #expect(search.texts.count == 200 && search.model.selection == 0)
    }

    @Test func returnPastesAndCloses() async throws {
        let search = await Search()
        await search.open()
        try search.down()
        try search.enter()
        #expect(search.calls == ["close", "paste 会議の時間を変更したいです"])
        #expect(!search.window.isOpen && !search.window.isVisible)

        await search.open()
        try search.control("m")
        #expect(search.calls.last == "paste 会議の資料を送ります")

        await search.open()
        search.window.click(2, count: 1)
        #expect(search.model.selection == 2 && search.window.isOpen)
        search.window.click(2, count: 2)
        #expect(search.calls.last == "paste 明日の会議はオンラインでお願いします")
    }

    /// What was found for less than what has been typed is still in the list then.
    @Test func keysForTheSelectionWaitForTheAnswer() async throws {
        let search = await Search()
        await search.open()
        try search.type("sanpo")
        try search.enter()
        #expect(search.window.isOpen && search.calls.isEmpty)
        await search.settle()
        #expect(search.calls == ["close", "paste 天気がよいので散歩します"])

        await search.open()
        try search.type("sanpo")
        try search.command("c")
        await search.settle()
        #expect(search.pasteboard.string(forType: .string) == "天気がよいので散歩します")

        try search.command("v")
        for _ in 0..<20 { try search.backspace() }
        await search.settle()
        try search.type("sanpo")
        try search.commandBackspace()
        #expect(!search.model.isAsking)
        await search.settle()
        #expect(search.model.isAsking)
        try search.enter()
        await search.settle()
        let left = try await search.store.search(SearchQuery("", dictionary: dictionary), limit: .max).sentences
        let others = meetings.reversed().filter { $0.text != "天気がよいので散歩します" }
        #expect(left.map(\.text) == others.map(\.text))
    }

    @Test func aKeyThatWaitsIsTakenBackByTheNextOne() async throws {
        let search = await Search()
        await search.open()
        try search.type("kaigi")
        try search.enter()
        try search.down()
        await search.settle()
        #expect(search.window.isOpen && search.calls.isEmpty)

        // Nor does it wait for something to be found.
        try search.type("zzz")
        try search.enter()
        await search.settle()
        for _ in 0..<3 { try search.backspace() }
        await search.settle()
        #expect(search.window.isOpen && search.calls.isEmpty && search.texts.count == 6)

        try search.type("s")
        try search.enter()
        search.window.click(1, count: 1)
        await search.settle()
        #expect(search.window.isOpen && search.calls.isEmpty)

        try search.type("i")
        try search.enter()
        try search.escape()
        await search.open()
        #expect(search.window.isOpen && search.calls == ["close"])
    }

    @Test func returnWithNothingSelectedDoesNothing() async throws {
        let search = await Search()
        await search.open()
        try search.type("zzz")
        await search.settle()
        try search.enter()
        try search.command("c")
        try search.commandBackspace()
        #expect(search.window.isOpen && search.calls.isEmpty && !search.model.isAsking)
    }

    @Test func escapeAndCommandWClose() async throws {
        let search = await Search()
        await search.open()
        try search.escape()
        #expect(search.calls == ["close"])
        search.window.hide()
        #expect(search.calls == ["close"])
        await search.open()
        try search.command("w")
        #expect(search.calls == ["close", "close"] && !search.window.isOpen)
    }

    @Test func thePasteboard() async throws {
        let search = await Search()
        await search.open()
        try search.command("c")
        #expect(search.pasteboard.string(forType: .string) == "会議の資料を送ります" && search.window.isOpen)
        search.pasteboard.clearContents()
        search.pasteboard.setString("散歩", forType: .string)
        try search.command("v")
        await search.settle()
        #expect(search.model.query.shown == "散歩" && search.texts == ["天気がよいので散歩します"])
        // Keys that mean nothing here are taken and do nothing.
        try search.command("q")
        search.window.panel.keyDown(with: try keyEvent("å", .option, plain: "a"))
        search.window.panel.keyDown(with: try keyEvent("\t", code: 48))
        #expect(search.window.isOpen && search.model.query.shown == "散歩" && search.calls.isEmpty)
    }

    @Test func deletingAsksFirst() async throws {
        let search = await Search()
        await search.open()
        try search.down()
        try search.commandBackspace()
        #expect(search.model.isAsking && search.window.view.footer.content == .asking)
        // Another key only takes the question back.
        try search.type("a")
        #expect(!search.model.isAsking && search.model.query.isEmpty && search.window.view.footer.content == .results("7 件"))
        try search.commandBackspace()
        try search.escape()
        #expect(!search.model.isAsking && search.window.isOpen && search.texts.count == meetings.count)
        try search.commandBackspace()
        try search.command("w")
        #expect(!search.model.isAsking && search.window.isOpen)
        // The list changes while the question is open.
        try search.commandBackspace()
        search.model.edit { $0.paste("会議") }
        #expect(search.model.isAsking)
        await search.settle()
        #expect(!search.model.isAsking && search.model.selection == 0)
        search.model.edit { $0.clear() }
        await search.settle()
        try search.down()

        try search.commandBackspace()
        try search.enter()
        await search.settle()
        #expect(!search.texts.contains("会議の時間を変更したいです") && search.texts.count == meetings.count - 1)
        #expect(search.model.selection == 1 && search.calls.isEmpty)
        let left = try await search.store.search(SearchQuery("", dictionary: dictionary), limit: .max).sentences
        #expect(left.map(\.text) == search.texts)

        // The last row.
        try search.commandDown()
        try search.commandBackspace()
        try search.enter()
        await search.settle()
        #expect(search.texts.count == meetings.count - 2 && search.model.selection == meetings.count - 3)
    }

    @Test func aHeldReturnAnswersNothing() async throws {
        let search = await Search()
        await search.open()
        try search.commandBackspace()
        let held = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: true, keyCode: 36))
        search.window.panel.keyDown(with: held)
        #expect(!search.model.isAsking && search.model.deletion == nil)
        search.window.panel.keyDown(with: held)
        #expect(search.calls.isEmpty && search.window.isOpen)
    }

    @Test func deletingThatFails() async throws {
        let search = await Search()
        await search.open()
        search.keys.state.withLock { $0.failsCreate = true }
        try search.commandBackspace()
        try search.enter()
        await search.settle()
        #expect(search.model.footer == .failed && search.window.view.footer.content == .failed)
        #expect(search.texts.count == meetings.count)
        try search.down()
        #expect(search.model.footer == .hints && search.model.selection == 1)
    }

    @Test func nothingToShow() async throws {
        let empty = await Search([])
        await empty.open()
        #expect(empty.model.message == .noRecords && empty.window.view.message == .noRecords)
        #expect(empty.window.view.footer.content == .empty && empty.window.view.detail.content == nil)
        try empty.type("a")
        await empty.settle()
        #expect(empty.window.view.message == .notFound("あ"))
        #expect(empty.model.message?.title == "「あ」に合う文はありません")

        let lost = await Search()
        lost.keys.state.withLock { $0.isLost = true }
        await lost.start()
        await lost.open()
        #expect(lost.texts.isEmpty && lost.model.message == .unreadable)
        #expect(lost.window.view.message == .unreadable && HistoryModel.Message.unreadable.detail?.contains("設定") == true)

        let locked = await Search()
        locked.keys.state.withLock { $0.failsKeys = true }
        await locked.start()
        await locked.open()
        #expect(locked.store.state == .failed && locked.model.message == .unreadable)
        try locked.type("a")
        await locked.settle()
        #expect(locked.model.message == .unreadable)
    }

    /// What has been committed since is found, and the window says that there is more.
    @Test func whatIsFoundWhileTheHistoryCannotBeRead() async throws {
        let search = await Search()
        search.keys.state.withLock { $0.failsKeys = true }
        await search.start()
        search.store.add(meetings[0].rows)
        await search.open()
        #expect(search.texts == [meetings[0].text] && search.model.message == nil)
        #expect(search.model.footer == .incomplete && search.window.view.footer.content == .incomplete)
        try search.commandBackspace()
        #expect(search.model.isAsking)
        try search.escape()
        #expect(search.model.footer == .incomplete)
        try search.type("a")
        await search.settle()
        #expect(search.model.message == .unreadable)
    }

    @Test func loadingIsSaidOnlyWhenItTakesLong() async throws {
        let search = await Search()
        search.store.queue.suspend()
        search.window.open()
        #expect(search.model.message == nil)
        try await wait { search.model.message != nil }
        #expect(search.model.message == .loading && search.window.view.message == .loading)
        search.store.queue.resume()
        await search.settle()
        #expect(search.model.message == nil && search.texts.count == meetings.count)
    }

    @Test func closingDropsEverything() async throws {
        let search = await Search()
        await search.open()
        try search.type("kaigi")
        await search.settle()
        try search.escape()
        #expect(search.texts.isEmpty && search.model.selection == nil && search.model.selected == nil)
        #expect(search.model.query.isEmpty && search.model.query.query.isEmpty)
        #expect(search.window.view.queryLine.content == .init())
        // A search that was under way when it closed brings nothing back.
        search.window.open()
        let task = try #require(search.model.searching)
        search.window.hide()
        await task.value
        #expect(search.texts.isEmpty)
        await search.open()
        #expect(search.texts.count == meetings.count && search.model.query.isEmpty)
    }

    @Test(arguments: [
        (at(2026, 12, 28, 14, 5), "今日", "今日 14:05"), (at(2026, 12, 28, 0, 0), "今日", "今日 0:00"),
        (at(2026, 12, 27, 14, 5), "昨日", "昨日 14:05"), (at(2026, 12, 26, 10, 32), "土曜", "土曜 10:32"),
        (at(2026, 12, 22, 9, 7), "火曜", "火曜 9:07"), (at(2026, 12, 21), "12月21日", "12月21日 12:00"),
        (at(2026, 1, 1), "1月1日", "1月1日 12:00"), (at(2025, 12, 24), "2025/12/24", "2025年12月24日 12:00"),
        (at(2026, 12, 28, 15, 1), "12月28日", "12月28日 15:01"), (at(2027, 1, 2), "2027/1/2", "2027年1月2日 12:00"),
    ])
    func dates(time: Date, day: String, spoken: String) {
        let text = DateText(time, now: now, calendar: tokyo)
        #expect(text.day == day && text.spoken == spoken)
    }

    @Test func theDateOfTheSelectedSentence() {
        let old = DateText(at(2025, 11, 2, 9, 5), now: now, calendar: tokyo)
        #expect(old.date == "11月2日" && old.year == "2025年" && old.clock == "9:05")
        #expect(DateText(at(2026, 12, 27), now: now, calendar: tokyo).year == nil)
        // The longest day of a row leaves room for the longest time.
        func width(_ text: String, _ weight: NSFont.Weight) -> CGFloat {
            TextLine(text, .monospacedDigitSystemFont(ofSize: 12, weight: weight), .black).width
        }
        #expect(HistoryView.margin + width("2025/12/24", .semibold) < HistoryView.columnEnd - width("23:59", .regular))
    }

    @Test func aDayIsSaidOnceAndInTheFirstRowInSight() async throws {
        // Three in every day.
        let all = (0..<60).map { Written(words: [("てんき", "天気\($0)番")], time: UInt32(now.timeIntervalSince1970) - 86400 * 400 + UInt32($0) * 28800) }
        let search = await Search(all)
        await search.open()
        let table = try #require(search.window.view.list.view.documentView as? NSTableView)
        func row(_ i: Int) throws -> SentenceCell.Content {
            search.window.view.layoutSubtreeIfNeeded()
            return try #require((table.view(atColumn: 0, row: i, makeIfNecessary: true) as? SentenceCell)?.content)
        }
        let days = try (0..<8).map { try row($0).showsDay }
        #expect(days[0] && (3...4).contains(days.filter { $0 }.count))
        #expect(try (0..<8).map { try row($0).hasLine } == [false] + days.dropFirst())
        let second = try #require(days.dropFirst().firstIndex(of: true)) + 1
        try #require(second + 1 < 8)
        // One row further, the day that the hidden row has said is said again.
        search.model.select(second + SentenceList.rows)
        #expect(table.rows(in: search.window.view.list.view.contentView.bounds).location == second + 1)
        #expect(try row(second + 1).showsDay && !row(second + 1).hasLine)
        search.model.select(0)
        #expect(try !row(second + 1).showsDay)
    }

    @Test func howManyWereFound() async throws {
        let search = await Search(numbered(250))
        await search.open()
        let footer = search.window.view.footer
        #expect(footer.content == .results("200 件以上"))
        #expect((footer.accessibilityValue() as? String)?.hasPrefix("200 件以上、Enter で") == true)
        search.model.select(190)
        await search.settle()
        #expect(footer.content == .results("250 件"))
        // Exactly as many as are looked for at first.
        let full = await Search(numbered(200))
        await full.open()
        #expect(full.window.view.footer.content == .results("200 件"))
    }

    @Test func theWholeSentenceInThreeLines() throws {
        let width = HistoryView.size.width - HistoryView.axis - HistoryView.margin
        func lines(_ text: String) -> [TextLine] { TextLine.lines(text, RowText.font, .black, width: width, limit: 3) }
        func count(_ line: TextLine) -> Int { CTLineGetStringRange(line.line).length }
        #expect(lines("会議の資料を送ります").count == 1 && lines("").isEmpty)
        let two = String(repeating: "会議の前に確かめます。", count: 5)
        #expect(lines(two).count == 2 && lines(two).map(count).reduce(0, +) == two.utf16.count)
        for long in [String(repeating: "会議の前に確かめます。", count: 40), String(repeating: "i", count: 5000), "一\n二\n三\n四\n五", "一\r\n二\r\n三 四"] {
            #expect(lines(long).count == 3 && lines(long).allSatisfy { $0.width < width + HistoryView.margin })
        }
        // Whether it goes on is seen from the glyph at its end.
        func ends(_ text: String) throws -> CGGlyph {
            let runs = CTLineGetGlyphRuns(try #require(lines(text).last).line) as! [CTRun]
            var glyph = CGGlyph()
            let run = try #require(runs.last)
            CTRunGetGlyphs(run, CFRange(location: CTRunGetGlyphCount(run) - 1, length: 1), &glyph)
            return glyph
        }
        let dots = try ends("…")
        #expect(try ends(String(repeating: "会議の前に確かめます。", count: 40)) == dots && ends(two) != dots)
    }

    /// Whatever is found or asked, the window stays as it is.
    @Test func theWindowKeepsItsSize() async throws {
        let long = written("かいぎ|のまえに", "会議|" + String(repeating: "の前に確かめます。", count: 60), at(2026, 12, 27, 20))
        let search = await Search(meetings + [long])
        let frame = search.window.panel.frame
        func check(_ line: Int = #line) {
            let view = search.window.view
            #expect(search.window.panel.frame == frame && view.frame.size == HistoryView.size, "line \(line)")
            #expect(view.detail.frame.maxY == view.footer.frame.minY && view.footer.frame.maxY == view.bounds.maxY, "line \(line)")
        }
        #expect(HistoryView.size == NSSize(width: 620, height: 448))
        await search.open()
        #expect(search.window.view.detail.content?.text == long.text)
        check()
        try search.down()
        #expect(search.window.view.detail.content?.text == "会議の資料を送ります")
        check()
        try search.commandBackspace()
        // What is asked about can be read to its end.
        #expect(search.window.view.footer.content == .asking && search.window.view.detail.content?.text == "会議の資料を送ります")
        check()
        try search.escape()
        try search.type("nantoka")
        await search.settle()
        #expect(search.window.view.message != nil && search.window.view.detail.content == nil)
        check()
        try search.escape()
        check()
    }

    @Test func aFindFarToTheRightIsBroughtIntoSight() throws {
        func row(_ text: String, _ find: String, width: CGFloat = 400) throws -> RowText {
            RowText(text, marks: [try #require(text.range(of: find))], width: width)
        }
        func marked(_ row: RowText) -> [String] { row.marks.map { (row.text as NSString).substring(with: $0) } }

        let near = try row("会議の資料を送ります", "資料")
        #expect(near.text == "会議の資料を送ります" && marked(near) == ["資料"])
        let long = String(repeating: "とても長い話です。", count: 10)
        let far = try row(long + "最後に会議の資料を送ります", "会議")
        #expect(far.text == "…です。最後に会議の資料を送ります" && marked(far) == ["会議"])
        // Beyond what is laid out at all.
        let farther = try row(String(repeating: "あ", count: 5000) + "会議", "会議")
        #expect(farther.text == "…ああああああ会議" && marked(farther) == ["会議"])
        let lines = try row("一行目\r\n二行目\tの会議", "会議")
        #expect(lines.text == "一行目  二行目 の会議" && marked(lines) == ["会議"])
        #expect(RowText(long, marks: [], width: 100).text == long)
    }

    @Test func voiceOverHearsWhatIsSelected() async throws {
        let search = await Search()
        search.isVoiceOverOn = true
        await search.open()
        #expect(search.said == ["会議の資料を送ります、昨日 14:05、7 件中 1 件目"])
        try search.type("kaigi")
        await search.settle()
        #expect(search.said.last == "会議の資料を送ります、昨日 14:05、6 件中 1 件目")
        try search.down()
        #expect(search.said.last == "会議の時間を変更したいです、土曜 10:32、6 件中 2 件目")
        // Nothing new.
        let count = search.said.count
        try search.control("a")
        #expect(search.said.count == count)
        try search.commandBackspace()
        #expect(search.said.last == "この文を履歴から消しますか? 元には戻せません。 Enter で消す、Esc でやめる")
        try search.enter()
        await search.settle()
        #expect(search.said.last == "明日の会議はオンラインでお願いします、木曜 12:00、5 件中 2 件目")
        try search.type("nantoka")
        await search.settle()
        #expect(search.said.last == "「なんとかかいぎ」に合う文はありません")
        // The next time it starts anew.
        try search.escape()
        search.said = []
        await search.open()
        #expect(search.said == ["会議の資料を送ります、昨日 14:05、6 件中 1 件目"])
    }

    @Test func voiceOverHearsThatThereAreMore() async throws {
        let search = await Search(numbered(250))
        search.isVoiceOverOn = true
        await search.open()
        #expect(search.said.count == 1 && search.said[0].hasPrefix("天気249番、") && search.said[0].hasSuffix("、200 件以上のうち 1 件目"))
    }

    @Test func nothingIsSaidWithoutVoiceOver() async throws {
        let search = await Search()
        await search.open()
        try search.down()
        #expect(search.said.isEmpty)
    }

    @Test func whatVoiceOverFindsInTheWindow() async throws {
        let search = await Search()
        await search.open()
        try search.type("kaigi")
        await search.settle()
        let view = search.window.view
        view.layoutSubtreeIfNeeded()
        #expect(view.queryLine.accessibilityRole() == .textField && view.queryLine.accessibilityLabel() == "履歴を探す")
        #expect(view.queryLine.accessibilityValue() as? String == "かいぎ")
        #expect(view.footer.accessibilityValue() as? String == "6 件、Enter で貼り付け、Command-C でコピー、Command-Delete で削除")
        #expect(view.detail.accessibilityValue() as? String == "会議の資料を送ります、12月27日 14:05")
        let table = try #require(view.list.view.documentView as? NSTableView)
        let cells = (0..<2).compactMap { table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? SentenceCell }
        #expect(cells.map { $0.accessibilityLabel() } == ["会議の資料を送ります、昨日 14:05", "会議の時間を変更したいです、土曜 10:32"])
        #expect(cells.map { $0.isAccessibilitySelected() } == [true, false])
    }

    /// The magnifier begins where the days do, and the query right after it.
    @Test func theMagnifierIsAtTheLeftEdge() throws {
        let line = QueryLineView(frame: NSRect(x: 0, y: 0, width: HistoryView.size.width, height: QueryLineView.height))
        for query in ["", "か", String(repeating: "かいぎのしりょう", count: 12)] {
            line.content = .init(shown: query, cursor: query.utf16.count, query: query)
            let image = try drawn(line)
            let magnifier = try #require(image.ink(from: 0, to: QueryLineView.textStart - 2))
            #expect(abs(magnifier.lowerBound - HistoryView.margin) <= 1 && magnifier.upperBound < QueryLineView.textStart - 6)
            let text = try #require(image.ink(from: QueryLineView.textStart - 2, to: HistoryView.size.width))
            // A letter has some room of its own, which depends on the typeface, and a long query is cut off anywhere.
            let gap = text.lowerBound - QueryLineView.textStart
            #expect(gap >= 0 && gap < 22, "\(query.count) letters begin \(gap) points after the magnifier")
            #expect(text.upperBound <= HistoryView.size.width - HistoryView.margin)
        }
    }

    /// Every opening makes a new window, so that this is also how it follows the settings.
    @Test(arguments: [Material.paper, .glass]) func theHistoryIsAsThePersonWantsIt(_ material: Material) async throws {
        guard material == .paper || Material.hasGlass else { return }
        let search = await Search()
        // Nothing may wait from here on: other tests would see this wish.
        let system = Material.ask
        defer { Material.ask = system }
        Material.ask = { material }
        let window = HistoryWindow(
            search.store, dictionary, pasteboard: search.pasteboard, speaker: Speaker(isOn: { false }, say: { _ in }))
        window.open()
        defer { window.hide() }
        let panel = window.panel
        let view = window.view
        #expect(!panel.isVisible && !panel.isKeyWindow && panel.hasShadow && !panel.isOpaque)
        #expect(panel.backgroundColor == NSColor.clear && panel.animationBehavior == .none)
        #expect(view.frame.size == HistoryView.size && panel.contentView?.frame.size == HistoryView.size)
        if #available(macOS 26.0, *) {
            let glass = glasses(panel)
            #expect(glass.count == (material == .glass ? 1 : 0))
            #expect(glass.allSatisfy { $0.cornerRadius == HistoryView.radius })
        }
        let below = view.detail.frame.maxY - 4
        for look in [NSAppearance.Name.aqua, .darkAqua] {
            let image = try drawn(view, look: look)
            #expect(image.alpha(0, 0) == 0 && image.alpha(1, HistoryView.size.height - 1.5) == 0)
            let ground = image.alpha(8, QueryLineView.height - 4)
            let quiet = image.alpha(8, below)
            if material == .paper {
                #expect(ground == 1 && quiet == 1)
            } else {
                // Where something is only shown, more paper lies on the glass.
                #expect(ground == 0 && abs(quiet - Glass.quiet) < 0.02, "\(quiet)")
            }
        }
    }

    @Test func theWindowIsHighInTheMiddle() {
        let frame = HistoryWindow.frame(NSRect(x: 0, y: 0, width: 1000, height: 800))
        #expect(frame == NSRect(x: 190, y: 176, width: 620, height: 448))
        // Larger, if the person wants large texts, but not larger than the screen.
        #expect(HistoryWindow.frame(NSRect(x: 0, y: 0, width: 2000, height: 1200), scale: 1.5).size == NSSize(width: 930, height: 672))
        let small = NSRect(x: 0, y: 0, width: 1000, height: 600)
        #expect(small.contains(HistoryWindow.frame(small, scale: 2)) && small.contains(HistoryWindow.frame(small)))
    }

    /// Draws the window's content into build/ui, to be looked at.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SURURI_PICTURES"] != nil))
    func historyPictures() async throws {
        let long = String(repeating: "打ち合わせの前に確認したいことがあります。", count: 3)
        let more = [
            written("うちあわせのまえに|つぎの|かいぎ|の|にっていです", long + "|次の|会議|の|日程です", at(2025, 11, 2)),
            written(
                "かいぎ|でつかうしりょうは|まえのひまでにいれておいてください",
                "会議|で使う資料は、|前の日までに共有のフォルダに入れておいてください。よろしくお願いします", at(2025, 11, 3)),
        ]
        let english = [
            written("ぷるりくえすとをかくにんしました", "GitHubのプルリクエストを確認しました", at(2026, 12, 28, 9, 12)),
            written("あたらしいりぽじとりはぎっとはぶにつくります", "新しいリポジトリはgithubに作ります", at(2026, 12, 22, 17, 40)),
        ]
        let cases: [(String, (Search) async throws -> Void)] = [
            ("results", { search in
                try search.type("kaigi")
                await search.settle()
                try search.down()
                try search.down()
            }),
            ("first", { search in
                try search.type("kaigi")
                await search.settle()
            }),
            ("all", { _ in }),
            ("english", { search in
                try search.type("github")
                await search.settle()
            }),
            ("delete", { search in
                try search.type("kaigi")
                await search.settle()
                try search.down()
                try search.commandBackspace()
            }),
            ("nothing", { search in
                try search.type("nantokakantoka")
                await search.settle()
            }),
            ("long", { search in
                try search.type("kaigi")
                await search.settle()
                try search.commandDown()
            }),
            ("scrolled", { search in try search.commandDown() }),
            ("failed", { search in
                search.keys.state.withLock { $0.failsCreate = true }
                try search.commandBackspace()
                try search.enter()
                await search.settle()
            }),
        ]
        let system = Palette.ask
        defer { Palette.ask = system }
        for (look, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            for (name, act) in cases {
                let search = await Search((more + meetings + english).sorted { $0.time < $1.time })
                await search.open()
                try await act(search)
                search.window.view.layoutSubtreeIfNeeded()
                try picture(search.window.view, size: HistoryView.size, look: appearance, name: "history-\(name)-\(look)")
                if name == "results" {
                    Palette.ask = { (.controlAccentColor, true) }
                    try picture(search.window.view, size: HistoryView.size, look: appearance, name: "history-contrast-\(look)")
                    Palette.ask = { (.systemGray, false) }
                    try picture(search.window.view, size: HistoryView.size, look: appearance, name: "history-graphite-\(look)")
                    Palette.ask = system
                }
            }
            let empty = await Search([])
            await empty.open()
            try picture(empty.window.view, size: HistoryView.size, look: appearance, name: "history-empty-\(look)")
            let lost = await Search()
            lost.keys.state.withLock { $0.isLost = true }
            await lost.start()
            await lost.open()
            try picture(lost.window.view, size: HistoryView.size, look: appearance, name: "history-unreadable-\(look)")
            // Only what has been committed since can be found.
            let part = await Search()
            part.keys.state.withLock { $0.failsKeys = true }
            await part.start()
            part.store.add(meetings.suffix(2).flatMap(\.rows))
            await part.open()
            try picture(part.window.view, size: HistoryView.size, look: appearance, name: "history-incomplete-\(look)")
            let many = await Search(numbered(250))
            await many.open()
            try picture(many.window.view, size: HistoryView.size, look: appearance, name: "history-many-\(look)")
        }
    }
}
