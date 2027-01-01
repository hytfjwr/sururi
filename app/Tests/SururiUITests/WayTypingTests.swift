import AppKit
import SururiCore
import Testing
@testable import SururiStore
@testable import SururiUI

/// Gives an answer only when the test lets it.
private actor SlowMaker: WayMaker {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var free = 0
    private(set) var asked: [String] = []

    /// Lets the next `count` answers go.
    func go(_ count: Int = 1) {
        for _ in 0..<count { if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() } }
    }

    private func turn(_ what: String) async throws {
        asked.append(what)
        if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
        try Task.checkCancellation()
    }

    func polite(_ text: String, _ manner: Int) async throws -> String? { try await turn("polite"); return "丁寧\(manner)" }
    func english(_ text: String) async throws -> [String] { try await turn("english"); return ["One.", "Two."] }
    func names(_ text: String) async throws -> [String] { try await turn("names"); return ["oneName", "one_name"] }
    func meaning(_ english: String) async throws -> String? { try await turn("meaning"); return "意味 " + english }
}

/// Answers at once with what the test has put in.
private struct FixedMaker: WayMaker {
    struct Failure: Error {}
    var polite: [String?] = [nil, nil]
    var english: [String]?
    var names: [String]?
    var meanings: [String: String] = [:]

    func polite(_ text: String, _ manner: Int) async throws -> String? { polite[manner] }
    func english(_ text: String) async throws -> [String] { if let english { english } else { throw Failure() } }
    func names(_ text: String) async throws -> [String] { if let names { names } else { throw Failure() } }
    func meaning(_ english: String) async throws -> String? { if let meaning = meanings[english] { meaning } else { throw Failure() } }
}

/// Shift and Enter in a field, while the ways are made.
@MainActor @Suite final class WayTypingTests {
    private let desk = Desk()
    private let maker = SlowMaker()
    private static let text = "明日は休む。"

    /// Nothing may still be asked for when the desk is gone.
    isolated deinit { desk.typing.deactivate() }

    private func ask(_ keys: String = "asitahayasumu.") throws {
        desk.preferences.offersWays = true
        desk.method.maker = maker
        desk.typing.activate()
        try desk.type(keys)
        try shiftEnter()
    }

    private func shiftEnter() throws { try desk.press(36, .shift, "\r") }

    private var shown: Ways? {
        guard desk.choices.isOpen, case .ways(let ways) = desk.choices.shown.last?.panel else { return nil }
        return ways
    }

    private func wait(for count: Int) async throws { try await SururiUITests.wait { self.shown?.all.count == count } }

    /// Until the maker has been asked for something.
    private func begin() async { while await maker.asked.isEmpty { await Task.yield() } }

    @Test func theyComeOneAfterTheOther() async throws {
        try ask()
        await desk.settle()
        #expect(shown == Ways(Self.text) && desk.field.marked.attributed.string == Self.text && desk.field.text.isEmpty)
        #expect(desk.field.marked.segments.map(\.style) == [.focused])
        await maker.go()
        try await wait(for: 1)
        await maker.go()
        try await wait(for: 2)
        // The selected one stays where it is when more come.
        try desk.press(125)
        await maker.go()
        try await wait(for: 4)
        #expect(shown?.selected == 1 && shown?.all.map(\.kind) == [.polite, .polite, .english, .english])
        #expect(shown?.isComplete == false)
        await maker.go(2)
        try await SururiUITests.wait { self.shown?.isComplete == true }
        #expect(shown?.all.map(\.meaning) == [nil, nil, "意味 One.", "意味 Two."])
        // The field has not been told the same again and again.
        #expect(desk.field.calls.count { $0 == .mark(Self.text) } == 1)
        try desk.enter()
        #expect(desk.field.text == "丁寧1" && desk.field.marked.isEmpty)
        await desk.settle()
        #expect(!desk.choices.isOpen && desk.typing.asking == nil)
    }

    @Test func enterBeforeAnythingIsThereCommitsNothing() async throws {
        try ask()
        try desk.enter()
        try shiftEnter()
        await maker.go()
        try await wait(for: 1)
        #expect(desk.field.text.isEmpty)
        // And it does not ask once more.
        #expect(await maker.asked.count <= 2)
        try desk.enter()
        #expect(desk.field.text == "丁寧0")
    }

    @Test func escapeEndsIt() async throws {
        try ask()
        let task = try #require(desk.typing.asking)
        await begin()
        try desk.press(53)
        #expect(task.isCancelled && desk.typing.asking == nil && desk.field.text.isEmpty)
        await maker.go(9)
        await task.value
        await desk.settle()
        #expect(shown == nil && desk.field.marked.attributed.string == Self.text)
        // The model is not asked for the rest.
        #expect(await maker.asked == ["polite"])
        try desk.enter()
        #expect(desk.field.text == Self.text)
    }

    /// What comes for a text that is gone does not get into the next one.
    @Test func typingOnEndsIt() async throws {
        try ask()
        let first = try #require(desk.typing.asking)
        await begin()
        try desk.type("sigotomoyasumu.")
        #expect(first.isCancelled && desk.typing.asking == nil && desk.field.text == Self.text)
        try shiftEnter()
        let second = try #require(desk.typing.asking)
        await maker.go()
        await first.value
        await desk.settle()
        #expect(shown?.all == [] && shown?.isComplete == false && !second.isCancelled)
        await maker.go()
        try await wait(for: 1)
        try desk.enter()
        #expect(desk.field.text == Self.text + "丁寧0")
    }

    @Test func theTextStaysWhenTheFocusGoes() async throws {
        try ask()
        await maker.go(3)
        try await wait(for: 4)
        try desk.press(125)
        desk.typing.deactivate()
        #expect(desk.field.text == Self.text && desk.field.marked.isEmpty && !desk.choices.isOpen && desk.typing.asking == nil)
        // What comes later changes nothing.
        let count = desk.field.calls.count
        await maker.go(9)
        for _ in 0..<5 { await desk.settle() }
        #expect(desk.field.calls.count == count && !desk.choices.isOpen)
    }

    @Test func aShortcutCommitsTheText() async throws {
        try ask()
        await maker.go()
        try await wait(for: 1)
        #expect(try !desk.press(8, .command, "c"))
        #expect(desk.field.text == Self.text && desk.typing.asking == nil)
    }

    @Test func aClickTakesOne() async throws {
        try ask()
        await maker.go(3)
        try await wait(for: 4)
        desk.choices.onPick(2)
        #expect(desk.field.text == "One." && desk.field.marked.isEmpty && desk.typing.asking == nil)
    }

    /// Nobody knows how a way is read, and nobody has typed it.
    @Test func onlyWhatWasTypedIsInTheHistory() async throws {
        try ask()
        await maker.go()
        try await wait(for: 1)
        try desk.enter()
        await desk.store.flush()
        #expect(desk.store.count == 0)
        try desk.type("asitahayasumu.")
        try shiftEnter()
        try desk.press(53)
        try desk.enter()
        await desk.store.flush()
        #expect(desk.store.count == 1)
    }

    /// The window must not cover the second line of what it is about.
    @Test func itStandsUnderTheLastLine() async throws {
        desk.field.rects = [0: NSRect(x: 100, y: 500, width: 1, height: 20), 5: NSRect(x: 60, y: 476, width: 1, height: 20)]
        try ask()
        await desk.settle()
        let place = try #require(desk.choices.shown.last?.anchor)
        #expect(shown != nil && place.minY == 476 && place.maxY == 520, "\(place)")
    }

    @Test func itSaysThatThereAreNone() async throws {
        desk.method.maker = FixedMaker()
        desk.preferences.offersWays = true
        try desk.type("asitahayasumu.")
        try shiftEnter()
        try await SururiUITests.wait { self.shown?.isInVain == true }
        #expect(desk.field.marked.attributed.string == Self.text && desk.field.text.isEmpty)
        try desk.enter()
        #expect(desk.field.text == Self.text)
    }

    @Test(arguments: ["off", "password", "nothing"]) func itIsEnterWhere(_ why: String) async throws {
        desk.preferences.offersWays = why != "off"
        desk.method.maker = why == "nothing" ? nil : maker
        desk.isSecure = why == "password"
        try desk.type("kaigi")
        try shiftEnter()
        await desk.settle()
        #expect(shown == nil && desk.field.text == "かいぎ" && desk.typing.asking == nil)
        #expect(await maker.asked.isEmpty)
    }

    @Test func aPasswordFieldEndsIt() async throws {
        try ask()
        await maker.go()
        try await wait(for: 1)
        desk.isSecure = true
        // What is on show is not taken there either.
        desk.choices.onPick(0)
        #expect(desk.field.text.isEmpty)
        try desk.press(125)
        #expect(desk.typing.asking == nil && desk.field.text.isEmpty)
        await desk.settle()
        #expect(shown == nil)
    }

    /// The reading of a word, and the practice of the welcome, which is the same for everybody.
    @Test(arguments: [Typing.Use.reading, .practice]) func notInTheseFields(_ use: Typing.Use) async throws {
        desk.preferences.offersWays = true
        desk.method.maker = maker
        let typing = Typing(desk.method, desk.field, use)
        for letter in "kaigi" { _ = typing.handle(try keyEvent(String(letter), code: 0)) }
        _ = typing.handle(try keyEvent("\r", code: 36, .shift))
        #expect(!desk.field.text.isEmpty && typing.asking == nil)
        #expect(await maker.asked.isEmpty)
    }
}

/// What this Mac makes of sentences that are made up, to be read. Only where Apple Intelligence is switched on.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SURURI_WAYS"] != nil))
func whatThisMacMakes() async throws {
    let maker = try #require(WaySupply.maker)
    print("it can make:", await WaySupply.ask())
    for text in [
        "明日は早めに上がります。", "資料を送ったから見ておいて。", "バッチが夜中に落ちていたので、もう一度回しました。", "未読の件数", "接続が切れたとき", "画像を縮める",
        "このアプリケーションはBloodで書かれています。", "ありがとう", "会議",
    ] {
        let start = ContinuousClock.now
        var first: Duration?
        var all: [Way] = []
        await maker.find(text) { ways in
            if first == nil, !ways.isEmpty { first = .now - start }
            all = ways
        }
        print("\(text)  first \(first.map { "\($0)" } ?? "none"), all \(ContinuousClock.now - start)")
        for way in all { print("    \(WaysView.title(way.kind)) \(way.text)\(way.meaning.map { "  = " + $0 } ?? "")") }
        #expect(!all.isEmpty && all.allSatisfy { $0.kind != .english || $0.meaning != nil })
    }
}

/// What is asked for, and in which order it is told.
@MainActor @Suite struct WayMakerTests {
    private func find(_ text: String, _ maker: FixedMaker) async -> [[Way]] {
        var told: [[Way]] = []
        await maker.find(text) { told.append($0) }
        return told
    }

    private let good = FixedMaker(
        polite: ["明日は休みます。", "明日はお休みします。"], english: ["I'll be off.", "Tomorrow is a holiday."], names: ["dayOff", "day_off"],
        meanings: ["I'll be off.": "休みます。", "Tomorrow is a holiday.": "明日は休日です。"])

    @Test func whatIsMadeOfASentence() async {
        let told = await find("明日は休む。", good)
        #expect(told.map(\.count) == [1, 2, 4, 4, 4])
        #expect(told.last == [
            Way("明日は休みます。", .polite), Way("明日はお休みします。", .polite), Way("I'll be off.", .english, meaning: "休みます。"),
            Way("Tomorrow is a holiday.", .english, meaning: "明日は休日です。"),
        ])
        // They only become more.
        for (before, after) in zip(told, told.dropFirst()) { #expect(after.prefix(before.count).map(\.text) == before.map(\.text)) }
    }

    @Test func whatIsPoliteAlreadyGetsNothingPolite() async {
        #expect(await find("明日は休みます。", good).last?.map(\.kind) == [.english, .english])
    }

    /// And of the English the most literal one.
    @Test func aPhraseGetsNames() async {
        let told = await find("休みの日", good)
        #expect(told.last == [Way("Tomorrow is a holiday.", .english, meaning: "明日は休日です。"), Way("dayOff", .name), Way("day_off", .name)])
        #expect(await find("休みの日", FixedMaker(english: good.english)).last?.map(\.text) == good.english)
    }

    @Test func whatFailsIsLeftOut() async {
        #expect(await find("明日は休む。", FixedMaker()).last == [])
        let same = FixedMaker(polite: ["明日は休みます。", "明日は休みます。"], english: ["Off."])
        #expect(await find("明日は休む。", same).last == [Way("明日は休みます。", .polite), Way("Off.", .english)])
        #expect(await find("明日は休む。", FixedMaker(polite: [nil, "明日は休みます。"])).last == [Way("明日は休みます。", .polite)])
    }

    /// Two that differ in nothing but the full stop are one, and it ends as the text does.
    @Test(arguments: [("ありがとう", "ありがとうございます"), ("ありがとう。", "ありがとうございます。"), ("ありがとう！", "ありがとうございます。")])
    func theEndIsThatOfTheText(_ text: String, _ polite: String) async {
        let maker = FixedMaker(polite: ["ありがとうございます。", text.last == "う" ? "ありがとうございます" : nil])
        #expect(await find(text, maker).last == [Way(polite, .polite)])
        // And what only adds one says nothing else.
        #expect(await find("会議", FixedMaker(polite: ["会議。", "会議です。"])).last == [Way("会議です", .polite)])
    }

    @Test(arguments: [
        ("明日は休みます。", true), ("資料を送りました", true), ("確認してください！", true), ("よろしいでしょうか？", true), ("いい天気ですね。", true),
        ("明日は休む。", false), ("資料を送った", false), ("確認して", false), ("いい天気だね。", false), ("ます目", false), ("", false),
    ])
    func whatIsPolite(_ text: String, _ isPolite: Bool) { #expect(Phrase.isPolite(text) == isPolite) }

    @Test(arguments: [
        ("未読の件数", true), ("画像を縮める", true), ("接続済みか", true), ("窓を閉じたとき", true), ("接続が切れたとき", true), ("最大の幅", true),
        ("明日は休む", false), ("資料を送りました", false), ("資料を送って", false), ("雨が降る日の予定", false), ("会議", false), ("それを見た", false),
        ("不要な分岐を消した。", false), ("とても長い名前の付いた関数を呼び出す処理の一覧", false), ("", false),
    ])
    func whatCouldBeAName(_ text: String, _ isName: Bool) { #expect(Phrase.isName(text) == isName) }

    @Test(arguments: [
        ("unreadCount", "unread_count"), ("isConnected", "is_connected"), ("parseURLString", "parse_url_string"), ("utf8Text", "utf8_text"), ("count", "count"), ("onHTTP", "on_http"),
    ])
    func namesWithTheirWordsApart(_ name: String, _ snake: String) { #expect(Phrase.snake(name) == snake) }

    /// In a terminal a line break runs a command, and the other signs can do as much.
    @Test(arguments: [
        ("  One. \n", "One."), ("One.\nTwo.", nil), ("One.\u{2028}Two.", nil), ("One.\u{1B}[2J", nil), ("One.\u{7}", nil), ("One.\tTwo.", nil), ("", nil), (" \n ", nil),
        (String(repeating: "a", count: 20), String(repeating: "a", count: 20)), (String(repeating: "a", count: 21), nil),
    ] as [(String, String?)])
    func anAnswerIsOneLine(_ answer: String, _ line: String?) { #expect(Phrase.line(answer, atMost: 20) == line) }
}
