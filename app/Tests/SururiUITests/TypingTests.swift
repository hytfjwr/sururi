import AppKit
import SururiCore
import SururiStore
import Synchronization
import Testing
@testable import SururiUI

/// A text field that notes what it is told.
@MainActor
final class FakeField: TextClient {
    enum Call: Equatable {
        case insert(String)
        case mark(String)
        case select(InputMode)
    }

    var calls: [Call] = []
    var text = ""
    var marked = Marked()
    var app: String? = "com.example.editor"
    var level = 3
    /// The rectangles of the characters. The app says nothing about those that are missing.
    var rects: [Int: NSRect] = [:]
    var asked: [Int] = []

    func insert(_ text: String) {
        calls.append(.insert(text))
        self.text += text
        marked = Marked()
    }

    func mark(_ marked: Marked) {
        calls.append(.mark(marked.attributed.string))
        self.marked = marked
    }

    func rect(at index: Int) -> NSRect? {
        asked.append(index)
        return rects[index]
    }

    func select(_ mode: InputMode) { calls.append(.select(mode)) }
}

@MainActor
final class FakeChoices: ChoiceWindow {
    var onPick: (Int) -> Void = { _ in }
    var shown: [(panel: Panel, anchor: NSRect, level: Int)] = []
    var isOpen = false

    func show(_ choices: Panel, at anchor: NSRect, level: Int) {
        shown.append((choices, anchor, level))
        isOpen = true
    }

    func hide() { isOpen = false }

    var texts: [String] {
        switch shown.last?.panel {
        case .suggestions(let list, _), .candidates(let list, _): list.map(\.text)
        default: []
        }
    }
}

final class MemoryKeys: KeyKeeper {
    private let kept = Mutex<[DataKey]>([])
    func keys() throws -> [DataKey] { kept.withLock { $0 } }
    func ids() throws -> [[UInt8]] { kept.withLock { $0.map(\.id) } }
    func remove(_ id: [UInt8]) throws { kept.withLock { $0.removeAll { $0.id == id } } }
    func create() throws -> DataKey {
        let key = DataKey.random()
        kept.withLock { $0.append(key) }
        return key
    }
}

/// An input method without windows, on a history and defaults of its own.
@MainActor
final class Desk {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sururi-ui-\(UUID().uuidString)", directoryHint: .isDirectory)
    let suite = "sururi-ui-\(UUID().uuidString)"
    let choices = FakeChoices()
    let field = FakeField()
    let preferences: Preferences
    let store: HistoryStore
    var isSecure = false
    private(set) lazy var method = InputMethod(
        dictionary, store, preferences, choices: choices, isSecure: { [unowned self] in isSecure })
    private(set) lazy var typing = Typing(method, field)

    init() {
        preferences = Preferences(UserDefaults(suiteName: suite)!)
        store = HistoryStore(directory: folder, keys: MemoryKeys(), seed: [], now: { 1_800_000_000 })
        store.start()
    }

    isolated deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    @discardableResult
    func type(_ text: String) throws -> [Bool] {
        try text.map { typing.handle(try keyEvent(String($0), code: $0 == " " ? 49 : 0)) }
    }

    @discardableResult
    func press(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], _ text: String = "") throws -> Bool {
        typing.handle(try keyEvent(text, code: code, flags))
    }

    func enter() throws { try press(36, [], "\r") }

    /// Lets the main queue do what waits there.
    func settle() async { await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } } }
}

@MainActor
@Suite struct TypingTests {
    @Test func typingConvertingAndCommitting() async throws {
        let desk = Desk()
        #expect(try desk.type("kaigi") == [true, true, true, true, true])
        #expect(desk.field.calls == ["ｋ", "か", "かい", "かいｇ", "かいぎ"].map { .mark($0) })
        try desk.type(" ")
        #expect(desk.field.marked.segments.map(\.style) == [.focused])
        try desk.enter()
        #expect(desk.field.text == "会議" && desk.field.marked.isEmpty)
        #expect(desk.field.calls.last == .insert("会議"))
        await desk.store.flush()
        #expect(desk.store.count == 1)
        // The app gets what is not for the input method.
        #expect(try !desk.press(36, [], "\r"))
        #expect(try !desk.press(123))
    }

    @Test func nothingIsSentTwice() throws {
        let desk = Desk()
        try desk.type("ka")
        let count = desk.field.calls.count
        // A key that does nothing here.
        #expect(try desk.press(122))
        #expect(desk.field.calls.count == count)
        #expect(try desk.press(53))
        #expect(desk.field.calls.last == .mark("") && desk.field.calls.count == count + 1)
    }

    @Test func aShortcutCommitsFirst() throws {
        let desk = Desk()
        try desk.type("ka")
        #expect(try !desk.press(8, .command, "c"))
        #expect(desk.field.calls.last == .insert("か"))
        #expect(try !desk.press(8, .command, "c"))
        #expect(desk.field.calls.filter { $0 == .insert("か") }.count == 1)
    }

    @Test func losingTheFocusCommitsOnce() async throws {
        let desk = Desk()
        desk.typing.activate()
        try desk.type("kai")
        await desk.settle()
        #expect(desk.choices.isOpen)
        desk.typing.commit()
        desk.typing.deactivate()
        #expect(desk.field.text == "かい" && !desk.choices.isOpen && !desk.typing.isActive)
    }

    @Test func theNextCompositionKnowsTheLastCommit() async throws {
        let desk = Desk()
        // A word that the dictionary does not have, committed as it is.
        try desk.type("nyororimosse")
        try desk.enter()
        try desk.type("nyororim")
        await desk.settle()
        #expect(desk.choices.texts.first == "にょろりもっせ")
        // Also right after a commit that starts the next one.
        try desk.press(48)
        try desk.type("k")
        #expect(desk.field.text == "にょろりもっせにょろりもっせ" && desk.field.marked.attributed.string == "ｋ")
    }

    @Test func nothingIsRecordedWhereItMustNotBe() async throws {
        let desk = Desk()
        func recorded(_ change: () -> Void) async throws -> Bool {
            change()
            let before = desk.store.count
            try desk.type("kaigi ")
            try desk.enter()
            await desk.store.flush()
            return desk.store.count > before
        }
        #expect(try await recorded {})
        #expect(try await !recorded { desk.preferences.recordsHistory = false })
        #expect(try await recorded { desk.preferences.recordsHistory = true })
        #expect(try await !recorded { desk.preferences.excludedApps = ["com.example.editor"] })
        #expect(desk.typing.obstacle == .excluded)
        #expect(try await recorded { desk.preferences.excludedApps = [] })
        #expect(try await !recorded { desk.isSecure = true })
        #expect(desk.typing.obstacle == .password)
    }

    @Test func aPasswordIsNotSuggestedFor() async throws {
        let desk = Desk()
        desk.isSecure = true
        try desk.type("kaig")
        await desk.settle()
        #expect(desk.choices.shown.isEmpty && desk.field.marked.attributed.string == "かいｇ")
    }

    @Test func modes() throws {
        let desk = Desk()
        try desk.type("ka")
        #expect(try desk.press(102))
        #expect(desk.field.calls.suffix(2) == [.insert("か"), .select(.roman)])
        #expect(try desk.type("ka") == [false, false])
        // The system says what it has been told. That is no news.
        let count = desk.field.calls.count
        desk.typing.select(.roman)
        #expect(desk.field.calls.count == count)
        desk.typing.select(.katakana)
        try desk.type("ka")
        #expect(desk.field.marked.attributed.string == "カ")
    }

    // MARK: The window of choices

    @Test func onlyTheLastChoicesAreShown() async throws {
        let desk = Desk()
        try desk.type("kaigi")
        #expect(desk.choices.shown.isEmpty)
        await desk.settle()
        #expect(desk.choices.shown.count == 1 && desk.choices.texts.first?.hasPrefix("会議") == true)
        // What waited is gone when there is nothing to choose any more.
        try desk.type("no")
        try desk.press(53)
        await desk.settle()
        #expect(!desk.choices.isOpen && desk.choices.shown.count == 1)
    }

    @Test func clicksPick() async throws {
        let desk = Desk()
        try desk.type("kaigi")
        await desk.settle()
        let second = desk.choices.texts[1]
        desk.choices.onPick(1)
        await desk.settle()
        #expect(desk.field.text == second && !desk.choices.isOpen)
        // In a conversion a click picks without committing. The second space opens the list.
        try desk.type("kaigi  ")
        await desk.settle()
        let third = desk.choices.texts[2]
        desk.choices.onPick(2)
        #expect(desk.field.text == second && desk.field.marked.attributed.string == third)
    }

    @Test func theWindowStaysWhereTheTextStarts() async throws {
        let desk = Desk()
        desk.field.level = 8
        for i in 0..<20 { desk.field.rects[i] = NSRect(x: 100 + 15 * Double(i), y: 500, width: 1, height: 18) }
        try desk.type("wata")
        await desk.settle()
        #expect(desk.choices.shown.last?.anchor.origin == NSPoint(x: 100, y: 500) && desk.choices.shown.last?.level == 8)
        // An app that changes its mind while the text grows.
        desk.field.rects[0] = NSRect(x: 0, y: 0, width: 1, height: 18)
        try desk.type("sinonamae")
        await desk.settle()
        #expect(desk.choices.shown.last?.anchor.origin == NSPoint(x: 100, y: 500))
        // The next phrase of a conversion has a place of its own.
        try desk.type("hanakanodesu  ")
        await desk.settle()
        try desk.press(124)
        await desk.settle()
        #expect(!desk.choices.isOpen)
        try desk.type(" ")
        await desk.settle()
        let focus = desk.field.marked.focus
        #expect(focus > 0 && desk.choices.shown.last?.anchor.minX == 100 + 15 * Double(focus))
    }

    @Test func theNextTextHasAPlaceOfItsOwn() async throws {
        let desk = Desk()
        desk.field.rects[0] = NSRect(x: 100, y: 500, width: 1, height: 18)
        try desk.type("kai")
        await desk.settle()
        // So fast that the window has no time to close in between.
        try desk.enter()
        desk.field.rects[0] = NSRect(x: 130, y: 500, width: 1, height: 18)
        try desk.type("kai")
        await desk.settle()
        #expect(desk.choices.isOpen && desk.choices.shown.last?.anchor.minX == 130)
    }

    @Test func theWindowKeepsBelowTextThatWraps() async throws {
        let desk = Desk()
        for i in 0..<4 { desk.field.rects[i] = NSRect(x: 700 + 15 * Double(i), y: 500, width: 1, height: 18) }
        for i in 4..<20 { desk.field.rects[i] = NSRect(x: 20 + 15 * Double(i - 4), y: 480, width: 1, height: 18) }
        try desk.type("watasi")
        await desk.settle()
        #expect(desk.choices.shown.last?.anchor == NSRect(x: 700, y: 500, width: 1, height: 18))
        try desk.type("nonama")
        await desk.settle()
        #expect(desk.choices.shown.last?.anchor == NSRect(x: 700, y: 480, width: 0, height: 38))
    }

    @Test func anAppThatDoesNotTellWhereItsTextIs() async throws {
        let desk = Desk()
        try desk.type("kai")
        await desk.settle()
        #expect(desk.choices.isOpen)
    }

    @Test func theLinesUnderTheText() {
        let marked = { () -> Marked in
            let desk = Desk()
            _ = try? desk.type("watasinonamaehanakanodesu ")
            return desk.field.marked
        }()
        let text = marked.attributed
        var styles: [Int] = []
        var clauses: [Int] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, _ in
            styles.append(attributes[.underlineStyle] as? Int ?? 0)
            clauses.append(attributes[.markedClauseSegment] as? Int ?? -1)
        }
        #expect(clauses == Array(0..<marked.segments.count) && marked.segments.count > 2)
        #expect(styles.first == NSUnderlineStyle.thick.rawValue && styles.dropFirst().allSatisfy { $0 == NSUnderlineStyle.single.rawValue })
    }
}
