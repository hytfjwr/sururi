import AppKit
import SururiCore
import SururiEngine
import Synchronization
import Testing
@testable import SururiStore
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
    var isVertical = false
    var selection: String?
    var asked: [Int] = []
    /// What else the app does while it takes a text or is asked for a place.
    var onInsert: () -> Void = {}
    var onRect: () -> Void = {}

    func insert(_ text: String) {
        calls.append(.insert(text))
        self.text += text
        marked = Marked()
        onInsert()
    }

    func mark(_ marked: Marked) {
        calls.append(.mark(marked.attributed.string))
        self.marked = marked
    }

    func place(at index: Int) -> TextPlace? {
        asked.append(index)
        onRect()
        return rects[index].map { TextPlace($0, isVertical: isVertical) }
    }

    func select(_ mode: InputMode) { calls.append(.select(mode)) }
}

@MainActor
final class FakeChoices: ChoiceWindow {
    var onPick: (Int) -> Void = { _ in }
    var shown: [(panel: Panel, anchor: NSRect, isVertical: Bool, level: Int)] = []
    var isOpen = false

    func show(_ choices: Panel, at anchor: TextPlace, level: Int) {
        shown.append((choices, anchor.rect, anchor.isVertical, level))
        isOpen = true
    }

    func hide() { isOpen = false }

    var texts: [String] {
        switch shown.last?.panel {
        case .suggestions(let list, _, _), .candidates(let list, _): list.map(\.text)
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

/// Hides nothing. What seals for real is tested with the store.
struct OpenSealer: Sealer {
    func seal(_ plain: Data) -> Data { plain }
    func open(_ sealed: Data) -> Data { sealed }
}

/// Everything that the tests write is in here. It goes when the last of them has ended: what a
/// store has been asked for may be written only after the end of its test.
let temporary: URL = {
    atexit { try? FileManager.default.removeItem(at: temporary) }
    return FileManager.default.temporaryDirectory.appending(path: "sururi-ui-test-\(getpid())", directoryHint: .isDirectory)
}()

/// An input method without windows, on a history and defaults of its own.
@MainActor
final class Desk {
    let folder = temporary.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let choices = FakeChoices()
    let field = FakeField()
    let preferences: Preferences
    let store: HistoryStore
    let words: WordStore
    var isSecure = false
    var front: String? = "com.example.editor"
    private let keys: KeyWatch
    private(set) lazy var method = InputMethod(
        dictionary, store, words, preferences, choices: choices, isSecure: { [unowned self] in isSecure },
        front: { [unowned self] in front }, keys: keys)
    private(set) lazy var typing = Typing(method, field)

    init(keys: KeyWatch = .none) {
        self.keys = keys
        // A path as the name keeps the file in the folder that is removed.
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        preferences = Preferences(UserDefaults(suiteName: folder.appending(path: "defaults").path)!)
        store = HistoryStore(directory: folder.appending(path: "history"), keys: MemoryKeys(), seed: [], now: { 1_800_000_000 })
        store.start()
        words = WordStore(file: folder.appending(path: "words"), sealer: OpenSealer())
        words.start()
    }

    /// Registers something once the file, which is not there, has been read.
    func register(_ reading: String, _ text: String, _ kind: UserWord.Kind = .word) async throws {
        try await wait { words.isLoaded }
        #expect(words.put(UserWord(reading: reading, text: text, kind: kind, time: 1_800_000_000)))
    }

    isolated deinit {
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

    /// Pausing, another app in the list, or the protection of a password may come while a word is typed.
    @Test func whatIsPartlyTypedWhereItMustNotBeIsNotRecorded() async throws {
        let desk = Desk()
        func recorded(
            _ change: () -> Void, back: () -> Void = {}, end: () async throws -> Void
        ) async throws -> Bool {
            await desk.store.flush()
            let before = desk.store.count
            try desk.type("kai")
            change()
            try desk.type("gi")
            back()
            try await end()
            await desk.store.flush()
            return desk.store.count > before
        }
        let enter = { @MainActor () async throws in try desk.enter() }
        #expect(try await recorded({}, end: enter))
        #expect(try await !recorded({ desk.preferences.recordsHistory = false }, end: enter))
        desk.preferences.recordsHistory = true
        #expect(try await !recorded({ desk.preferences.excludedApps = ["com.example.editor"] }, end: enter))
        desk.preferences.excludedApps = []
        #expect(try await !recorded({ desk.isSecure = true }, end: enter))
        desk.isSecure = false
        // Allowed again before the end.
        #expect(try await !recorded(
            { desk.preferences.recordsHistory = false }, back: { desk.preferences.recordsHistory = true }, end: enter))
        #expect(try await !recorded({ desk.isSecure = true }, back: { desk.isSecure = false }, end: enter))
        #expect(try await recorded({}, end: enter))

        // No key comes between the change and the end.
        #expect(try await !recorded({}) {
            desk.preferences.recordsHistory = false
            desk.typing.commit()
        })
        desk.preferences.recordsHistory = true
        #expect(try await !recorded({}) {
            await desk.settle()
            desk.preferences.recordsHistory = false
            desk.choices.onPick(0)
        })
        desk.preferences.recordsHistory = true
        #expect(try await !recorded({}) {
            desk.isSecure = true
            desk.typing.select(.roman)
        })
    }

    /// A text that is too long is committed up to the cursor. The rest of it is still what was typed there.
    @Test func whatIsLeftOfSuchATextIsNotRecordedEither() async throws {
        for isSecure in [false, true] {
            let desk = Desk()
            desk.isSecure = isSecure
            try desk.type(String(repeating: "a", count: 240))
            for _ in 0..<2 { try desk.press(123) }
            desk.isSecure = false
            try desk.type("ka")
            #expect(desk.field.text.count == 238 && desk.field.marked.attributed.string == "かああ")
            try desk.enter()
            await desk.store.flush()
            #expect((desk.store.count == 0) == isSecure)
            // The next text is a new one.
            try desk.type("kaigi ")
            try desk.enter()
            await desk.store.flush()
            #expect(desk.store.count > 0)
        }
    }

    /// The key that ends one text begins the next. While the app takes the first, recording is allowed again.
    @Test func whatBeginsWhereItMustNotBeIsNotRecorded() async throws {
        let desk = Desk()
        try desk.type("ka ")
        desk.preferences.recordsHistory = false
        desk.field.onInsert = { [unowned desk] in
            desk.field.onInsert = {}
            desk.preferences.recordsHistory = true
        }
        try desk.type("i")
        try desk.enter()
        await desk.store.flush()
        #expect(desk.store.count == 0 && desk.field.text.hasSuffix("い"))
        try desk.type("i")
        try desk.enter()
        await desk.store.flush()
        #expect(desk.store.count == 1)
    }

    @Test(arguments: [nil, ""]) func anAppThatIsNotKnownYetMayBeOneThatIsLeftOut(_ unknown: String?) async throws {
        let desk = Desk()
        desk.preferences.excludedApps = ["com.example.secrets"]
        desk.field.app = unknown
        try desk.type("kaigi")
        // It must not change its mind in the middle of a word.
        desk.field.app = "com.example.secrets"
        try desk.enter()
        try desk.type("kaigi")
        try desk.enter()
        await desk.store.flush()
        #expect(desk.store.count == 0 && desk.typing.obstacle == .excluded)

        let other = Desk()
        other.field.app = unknown
        try other.type("kaigi")
        try other.enter()
        other.field.app = "com.example.editor"
        try other.type("kaigi")
        try other.enter()
        await other.store.flush()
        #expect(other.store.count == 1 && other.typing.obstacle == nil)
    }

    @Test func aPasswordThatBeginsInTheMiddleDropsTheSuggestions() async throws {
        let desk = Desk()
        try desk.type("nyororimosse")
        try desk.enter()
        try desk.type("nyoro")
        await desk.settle()
        #expect(desk.choices.isOpen && desk.choices.texts.first == "にょろりもっせ")
        desk.isSecure = true
        try desk.type("r")
        await desk.settle()
        #expect(!desk.choices.isOpen && desk.field.marked.attributed.string == "にょろｒ")
        // Nor does a conversion know the history.
        try desk.type("imosse  ")
        await desk.settle()
        #expect(!desk.choices.texts.dropFirst(2).contains("にょろりもっせ"))
    }

    @Test func whatHasBeenDeletedIsNotSuggestedAgain() async throws {
        let desk = Desk()
        try desk.type("nyororimosse")
        try desk.enter()
        try desk.type("nyoro")
        await desk.settle()
        #expect(desk.choices.texts.first == "にょろりもっせ")
        try await desk.store.deleteAll()
        try desk.type("rim")
        await desk.settle()
        #expect(!desk.choices.isOpen || !desk.choices.texts.contains("にょろりもっせ"))
    }

    /// Nor can it be chosen from what is on the screen, which would record it once more.
    @Test func whatHasBeenDeletedCannotBeChosen() async throws {
        let desk = Desk()
        try desk.type("nyororimosse")
        try desk.enter()
        try desk.type("nyoro")
        await desk.settle()
        #expect(desk.choices.isOpen && desk.choices.texts.first == "にょろりもっせ")
        try await desk.store.deleteAll()
        try desk.press(48, [], "\t")
        try desk.enter()
        await desk.store.flush()
        #expect(desk.field.text.count > 7 && desk.field.text != "にょろりもっせにょろりもっせ")
        let index = desk.store.past
        for part in [index.main, index.recent] {
            #expect(part.withUnsafeBytes { Data($0).range(of: Data("にょろりもっせ".utf8)) } == nil)
        }
    }

    /// A password begins after the key, before the choices for it are drawn, or while one is chosen.
    @Test func aPasswordThatBeginsHidesWhatTheHistorySuggests() async throws {
        let desk = Desk()
        try desk.type("nyororimosse")
        try desk.enter()
        try desk.type("nyoro")
        desk.isSecure = true
        await desk.settle()
        #expect(desk.choices.shown.isEmpty && !desk.choices.isOpen)

        desk.isSecure = false
        try desk.type("r")
        await desk.settle()
        #expect(desk.choices.texts.first == "にょろりもっせ")
        try desk.press(48, [], "\t")
        await desk.settle()
        let count = desk.choices.shown.count
        desk.isSecure = true
        for _ in 0..<3 { try desk.press(48, [], "\t") }
        await desk.settle()
        #expect(desk.choices.shown.count == count && !desk.choices.isOpen)
        // What has been chosen is a part of the text by now.
        #expect(desk.field.marked.attributed.string == "にょろりもっせ")
        try desk.press(53)
        await desk.settle()
        #expect(!desk.choices.isOpen && desk.field.marked.attributed.string == "にょろｒ")
    }

    /// A click takes nothing from a window that is out of date, and closes it.
    @Test(arguments: ["deleted", "password"])
    func aClickOnWhatMayNotBeShownAnyMore(_ how: String) async throws {
        let desk = Desk()
        try desk.type("nyororimosse")
        try desk.enter()
        try desk.type("nyororim")
        await desk.settle()
        #expect(desk.choices.isOpen && desk.choices.texts.first == "にょろりもっせ")
        if how == "deleted" { try await desk.store.deleteAll() } else { desk.isSecure = true }
        desk.choices.onPick(0)
        await desk.settle()
        #expect(!desk.choices.isOpen && desk.field.text == "にょろりもっせ")
        #expect(desk.field.marked.attributed.string == "にょろりｍ")
        // What is typed goes on.
        try desk.type("o")
        await desk.settle()
        #expect(desk.field.marked.attributed.string == "にょろりも")
        #expect(!desk.choices.isOpen || !desk.choices.texts.contains("にょろりもっせ"))
        try desk.enter()
        #expect(desk.field.text == "にょろりもっせにょろりも")
        await desk.store.flush()
        #expect(desk.store.count == 1)
    }

    @Test(arguments: ["deleted", "password"])
    func whatMayNotBeShownAnyMoreWhileTheAppIsAskedForThePlace(_ how: String) async throws {
        let desk = Desk()
        try desk.type("nyororimosse")
        try desk.enter()
        try desk.type("nyoro")
        desk.field.onRect = { [unowned desk] in
            if how == "deleted" {
                desk.store.queue.sync { desk.store.live.replaceMain(.empty, removes: true) }
            } else {
                desk.isSecure = true
            }
        }
        await desk.settle()
        #expect(desk.choices.shown.isEmpty && !desk.choices.isOpen)
        #expect(desk.field.marked.attributed.string == "にょろ")
    }

    /// A key can commit a conversion and begin the next text. The record of the one changes what would be
    /// suggested for the other, but the next key still takes what is on the screen.
    @Test(arguments: [("oto", "oka", "o"), ("asita", "asa", "a"), ("inu", "ike", "i"), ("uta", "umi", "u")])
    func tabTakesWhatIsShown(_ before: String, _ last: String, _ next: String) async throws {
        let desk = Desk()
        try desk.type(before + " ")
        try desk.enter()
        try desk.type(last + " " + next)
        await desk.settle()
        let shown = desk.choices.texts
        #expect(desk.choices.isOpen && !shown.isEmpty)
        try desk.press(48, [], "\t")
        #expect(desk.field.marked.attributed.string == shown.first)
        // From the next letter on it is known.
        try desk.press(53)
        try desk.type(String(last.dropFirst()))
        await desk.settle()
        #expect(desk.choices.texts.contains { desk.field.text.hasSuffix($0) })
    }

    /// A conversion is open when a password begins: what is chosen stays, and the history says nothing.
    @Test func aPasswordThatBeginsInAConversion() async throws {
        let desk = Desk()
        // The past puts what is rare in front.
        try desk.type("kami   ")
        await desk.settle()
        let rare = desk.field.marked.attributed.string
        try desk.enter()
        await desk.store.flush()
        try desk.type("kami ")
        #expect(desk.field.marked.attributed.string == rare)
        desk.isSecure = true
        try desk.type(" ")
        await desk.settle()
        let private_ = Desk()
        private_.isSecure = true
        try private_.type("kami  ")
        await private_.settle()
        #expect(desk.choices.texts == [rare] + private_.choices.texts.filter { $0 != rare })
    }

    /// There is one for every text field that has been used, and an index can be large.
    @Test func aFieldWithoutTextHoldsNoIndex() async throws {
        let desk = Desk()
        for end in [36, 53] as [UInt16] {
            try desk.type("kaigi")
            try desk.press(end)
            weak let index = desk.store.past.recent
            #expect(index != nil)
            // Another field adds a record, so that there is a new index.
            let other = Typing(desk.method, FakeField())
            for key in "yotei" { _ = other.handle(try keyEvent(String(key))) }
            other.commit()
            #expect(index == nil)
        }
    }

    @Test func aPasswordIsNotSuggestedFor() async throws {
        let desk = Desk()
        desk.isSecure = true
        try desk.type("kaig")
        await desk.settle()
        #expect(desk.choices.shown.isEmpty && desk.field.marked.attributed.string == "かいｇ")
    }

    /// The app writes it itself.
    @Test func aCharacterOfAnotherLayoutEndsTheText() throws {
        let desk = Desk()
        for (before, text) in [("ka", "か"), ("ka ", "化"), ("ka\t", nil)] as [(String, String?)] {
            desk.field.text = ""
            for c in before { _ = try c == "\t" ? desk.press(48) : desk.type(String(c)).first }
            let shown = desk.field.marked.attributed.string
            #expect(try desk.type("é") == [false])
            #expect(desk.field.text == shown && desk.field.marked.isEmpty)
            if let text { #expect(shown == text || before.hasSuffix(" ")) }
        }
        // A key that writes nothing changes nothing.
        try desk.type("ka")
        #expect(try desk.press(122, .function, "\u{F704}"))
        #expect(desk.field.marked.attributed.string == "か")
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

    /// The window is drawn after the key has been answered, and may be clicked before.
    @Test func aClickOnChoicesOfThePastIsNotTaken() async throws {
        let desk = Desk()
        try desk.type("kaigi")
        await desk.settle()
        try desk.type("no")
        desk.choices.onPick(0)
        #expect(desk.field.text.isEmpty && desk.field.marked.attributed.string == "かいぎの")
        await desk.settle()
        let first = desk.choices.texts[0]
        desk.choices.onPick(0)
        #expect(desk.field.text == first)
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

    /// Vertical lines go on to the left.
    @Test func theWindowDoesNotCoverTheNextVerticalLine() async throws {
        let desk = Desk()
        desk.field.isVertical = true
        for i in 0..<4 { desk.field.rects[i] = NSRect(x: 700, y: 60 - 15 * Double(i), width: 18, height: 1) }
        for i in 4..<20 { desk.field.rects[i] = NSRect(x: 676, y: 600 - 15 * Double(i - 4), width: 18, height: 1) }
        try desk.type("kaigi")
        await desk.settle()
        #expect(desk.choices.shown.last?.anchor == NSRect(x: 700, y: 60, width: 18, height: 1))
        #expect(desk.choices.shown.last?.isVertical == true)
        try desk.type("situwoyoyaku")
        await desk.settle()
        #expect(desk.choices.shown.last?.anchor == NSRect(x: 676, y: 60, width: 42, height: 1))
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

    /// The panel for saving is an app of its own, but what is typed there is the business of the one
    /// in front.
    @Test func aPanelOfAnAppThatIsLeftOut() async throws {
        let desk = Desk()
        desk.preferences.excludedApps = ["com.example.secrets"]
        desk.field.app = "com.example.panels"
        desk.front = "com.example.secrets"
        try desk.type("kaigi")
        try desk.enter()
        await desk.store.flush()
        #expect(desk.store.count == 0 && desk.typing.obstacle == .excluded)
        for front in ["com.example.editor", nil] {
            desk.front = front
            #expect(desk.typing.obstacle == nil)
        }
        try desk.type("kaigi")
        try desk.enter()
        await desk.store.flush()
        #expect(desk.store.count == 1)
    }

    /// While a slow app is asked for the place, the person goes to another one.
    @Test func theTextEndsWhileTheAppIsAskedForThePlace() async throws {
        let desk = Desk()
        desk.typing.activate()
        try desk.type("kai")
        desk.field.onRect = { [unowned desk] in
            desk.field.onRect = {}
            desk.typing.deactivate()
        }
        await desk.settle()
        #expect(desk.field.text == "かい" && !desk.choices.isOpen && desk.choices.shown.isEmpty)
        // The next text begins as always.
        desk.typing.activate()
        try desk.type("kai")
        await desk.settle()
        #expect(desk.choices.isOpen)
    }

    /// Only the choices for what is there now are shown.
    @Test func aKeyComesWhileTheAppIsAskedForThePlace() async throws {
        let desk = Desk()
        try desk.type("kai")
        desk.field.onRect = { [unowned desk] in
            desk.field.onRect = {}
            _ = try? desk.type("gi")
        }
        await desk.settle()
        #expect(desk.choices.isOpen && desk.choices.shown.count == 1 && desk.choices.texts.contains("会議"))
    }

    /// That key leaves nothing to choose.
    @Test func theCursorMovesWhileTheAppIsAskedForThePlace() async throws {
        let desk = Desk()
        try desk.type("kai")
        desk.field.onRect = { [unowned desk] in
            desk.field.onRect = {}
            _ = try? desk.press(123)
        }
        await desk.settle()
        #expect(!desk.choices.isOpen && desk.choices.shown.isEmpty && desk.field.marked.attributed.string == "かい")
    }

    @Test func aPlaceThatTheAppTellsLate() async throws {
        let desk = Desk()
        try desk.type("kai")
        await desk.settle()
        let somewhere = try #require(desk.choices.shown.last?.anchor)
        #expect(somewhere.width == 0)
        desk.field.rects[0] = NSRect(x: 100, y: 500, width: 1, height: 18)
        try desk.type("gi")
        await desk.settle()
        #expect(desk.choices.shown.last?.anchor == NSRect(x: 100, y: 500, width: 1, height: 18))
    }

    /// The app moves the focus while it takes the finished text, before the letter that ended it is
    /// in the field.
    @Test func theFocusMovesWhileATextIsTaken() async throws {
        let desk = Desk()
        desk.typing.activate()
        try desk.type("kaigi ")
        desk.field.onInsert = { [unowned desk] in
            desk.field.onInsert = {}
            desk.typing.deactivate()
        }
        try desk.type("k")
        await desk.settle()
        #expect(desk.field.marked.isEmpty && desk.field.text.hasPrefix("会議") && !desk.choices.isOpen)
        #expect(desk.field.calls.last == .insert(String(desk.field.text.dropFirst(2))))
        await desk.store.flush()
        #expect(desk.store.count >= 1)
        // Nothing of it is left for the next text.
        desk.typing.activate()
        try desk.type("asita ")
        try desk.enter()
        #expect(desk.field.text.hasSuffix("明日"))
    }

    /// The system is told about the mode that the key has switched to, whatever the app does.
    @Test func theFocusMovesWhileTheModeChanges() async throws {
        let desk = Desk()
        desk.typing.activate()
        try desk.type("kaigi")
        desk.field.onInsert = { [unowned desk] in
            desk.field.onInsert = {}
            desk.typing.deactivate()
        }
        try desk.press(102)
        #expect(desk.field.text == "かいぎ" && desk.field.calls.last == .select(.roman))
    }
}
