import AppKit
import SururiCore
import SururiEngine
import Testing
@testable import SururiUI

/// The practice of the welcome by itself, with the real engine and dictionary, in a window that is never shown.
/// The time is told by the test.
@MainActor
private final class Practice {
    let desk = Desk()
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: WelcomeStage.size), styleMask: [.titled], backing: .buffered, defer: true)
    let sheet: TypeSheet
    var turns = 0
    var said: [String] = []

    init(moves: Bool = true, speaks: Bool = false) {
        var turn: () -> Void = {}
        sheet = TypeSheet(.light, moves: moves, desk.method) { if case .goOn = $0 { turn() } }
        turn = { [unowned self] in turns += 1 }
        sheet.speaker = Speaker(isOn: { speaks }, say: { [unowned self] in said.append($0) })
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(sheet)
        window.makeFirstResponder(sheet.field)
        pass(4)
    }

    /// The field commits what is left in it, for which it needs the desk.
    isolated deinit { sheet.removeFromSuperview() }

    var field: OwnField { sheet.field }
    var used: Set<TypeSheet.Hint> { sheet.used }

    func pass(_ seconds: Double) { for _ in 0..<Int((seconds * 20).rounded()) { sheet.advance(by: 0.05) } }

    func press(_ text: String, _ code: UInt16 = 0) throws {
        sheet.makeWay()
        field.keyDown(with: try keyEvent(text, code: code))
    }

    /// Letters and spaces, and `>` for tab and `|` for return.
    func type(_ keys: String) throws {
        for key in keys {
            switch key {
            case " ": try press(" ", 49)
            case ">": try press("\t", 48)
            case "|": try press("\r", 36)
            default: try press(String(key))
            }
        }
    }

    /// What the window of choices shows.
    func choices() async -> [String] {
        await desk.settle()
        return desk.choices.isOpen ? desk.choices.texts : []
    }

    /// What can be read on the page.
    var texts: [String] { all(sheet).compactMap { $0 as? NSTextField }.filter { !$0.isHidden && $0.alphaValue > 0.01 }.map(\.stringValue) }
    func shows(_ lesson: TypeSheet.Lesson) -> Bool { sheet.lesson.keys == lesson.keys && texts.contains(lesson.words) && texts.contains(lesson.keys) }
    var wanted: [TypeSheet.Hint] { zip(TypeSheet.Hint.allCases, names).filter { $1.isWanted }.map(\.0) }
    var lit: [TypeSheet.Hint] { zip(TypeSheet.Hint.allCases, names).filter { $1.isLit }.map(\.0) }
    private var names: [KeyName] { all(sheet).compactMap { $0 as? KeyName } }
    private func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
}

@MainActor @Suite struct PracticeTests {
    private typealias Sheet = TypeSheet

    @Test(arguments: [false, true]) func fromOneKeyToTheNextAndOn(moves: Bool) async throws {
        let it = Practice(moves: moves)
        #expect(it.shows(Sheet.sentence) && it.texts.contains(Sheet.example) && it.wanted == [.space] && it.lit == [])
        try it.type(Sheet.sentence.keys)
        #expect(it.used == [] && !it.texts.contains(Sheet.example))
        try it.type(" ")
        it.pass(0.1)
        // The keys that are shown write what is shown.
        #expect(it.field.string == Sheet.example && it.used == [.space] && it.wanted == [.enter])
        // However long the person looks at it.
        it.pass(20)
        #expect(it.shows(Sheet.sentence) && it.field.hasMarkedText())
        try it.type("|")
        it.pass(0.5)
        #expect(it.used == [.space, .enter] && it.shows(Sheet.sentence) && it.field.text == Sheet.example)
        it.pass(3)
        #expect(it.shows(Sheet.again) && !it.texts.contains(Sheet.sentence.words) && it.wanted == [.tab] && it.lit == [.space, .enter])
        #expect(it.field.string == "" && it.field.alphaValue == 1 && it.texts.contains(Sheet.example))
        it.pass(20)
        #expect(it.turns == 0)
        try it.type(Sheet.again.keys)
        #expect(await it.choices().first == Sheet.example)
        try it.type(">")
        #expect(it.used.count == 3 && it.field.string == Sheet.example)
        try it.type("|")
        it.pass(0.8)
        #expect(it.turns == 0 && it.field.text == Sheet.example)
        it.pass(20)
        #expect(it.turns == 1 && it.wanted == [] && it.said == [])
        await it.desk.store.flush()
        #expect(it.desk.store.count == 0)
    }

    /// Phrase by phrase it is still one sentence, and comes back as one.
    @Test func inPieces() throws {
        let it = Practice()
        try it.type("konoapurike-shonha |")
        it.pass(6)
        #expect(it.shows(Sheet.sentence) && it.field.text == "このアプリケーションは")
        try it.type("Blooddekakareteimasu. |")
        #expect(it.field.text == Sheet.example)
        it.pass(3)
        #expect(it.shows(Sheet.again))
        try it.type("kono>|")
        #expect(it.field.text == Sheet.example)
        it.pass(3)
        #expect(it.turns == 1)
    }

    /// Whoever writes something of their own gets that back, too.
    @Test(arguments: [("kono", nil), ("ashitaha", "明日は会議です")]) func aTextOfTheirOwn(keys: String, whole: String?) throws {
        let it = Practice()
        try it.type("ashitahakaigidesu |")
        #expect(it.field.text == "明日は会議です")
        it.pass(2.5)
        #expect(it.shows(Sheet.sentence))
        it.pass(2)
        #expect(it.shows(Sheet.again) && it.field.text == "")
        try it.type(keys + ">|")
        #expect(it.field.text == whole ?? Sheet.example)
        it.pass(3)
        #expect(it.turns == 1)
    }

    @Test func withoutSpace() throws {
        let it = Practice()
        try it.type("arigatou|")
        #expect(it.used == [.enter])
        it.pass(5)
        #expect(it.shows(Sheet.conversion) && it.wanted == [.space] && it.texts.contains("変換"))
        try it.type("henkan |")
        #expect(it.field.text == "変換")
        it.pass(3)
        #expect(it.shows(Sheet.again) && it.wanted == [.tab])
        try it.type("kono>|")
        #expect(it.field.text == Sheet.example)
        it.pass(3)
        #expect(it.turns == 1)
    }

    /// In whatever order.
    @Test func tabBeforeAnythingElse() throws {
        let it = Practice()
        try it.type("arigat>")
        #expect(it.used == [.tab])
        try it.type("|")
        it.pass(5)
        #expect(it.shows(Sheet.conversion) && it.lit == [.enter, .tab])
        try it.type("henkan ")
        #expect(it.used.count == 3)
        it.pass(2)
        #expect(it.turns == 0)
        it.pass(1)
        #expect(it.turns == 1)
    }

    /// Return is missing, but there is nothing more to learn.
    @Test func leftWithAChoice() throws {
        let it = Practice()
        try it.type(Sheet.sentence.keys + " |")
        it.pass(3)
        try it.type("kono>")
        it.pass(2)
        #expect(it.turns == 0)
        // Another key, and the time begins anew.
        try it.type(">")
        it.pass(2)
        #expect(it.turns == 0 && it.field.hasMarkedText())
        it.pass(1)
        #expect(it.turns == 1)
    }

    @Test func aRoundWithoutTab() throws {
        let it = Practice()
        try it.type(Sheet.sentence.keys + " |")
        it.pass(3)
        for _ in 0..<2 {
            try it.type("kono|")
            #expect(it.field.text == "この")
            it.pass(5)
            #expect(it.shows(Sheet.again) && it.field.text == "" && it.turns == 0 && it.wanted == [.tab])
        }
        try it.type("kono>|")
        #expect(it.field.text == Sheet.example)
    }

    @Test func aKeyBeforeTheOldTextHasFaded() throws {
        let it = Practice()
        try it.type(Sheet.sentence.keys + " |")
        it.pass(1.2)
        #expect(it.sheet.lesson.keys == Sheet.again.keys && it.field.text == Sheet.example && it.field.alphaValue < 1)
        try it.type("k")
        #expect(it.field.string == "ｋ" && it.field.alphaValue == 1)
        it.pass(3)
        #expect(it.field.string == "ｋ" && it.field.alphaValue == 1)
        try it.type("ono>|")
        #expect(it.field.text == Sheet.example)
    }

    /// Nobody is interrupted while they write.
    @Test func onlyAfterAPause() throws {
        let it = Practice()
        try it.type(Sheet.sentence.keys + " |")
        it.pass(0.7)
        try it.type("ki")
        it.pass(20)
        #expect(it.shows(Sheet.sentence) && it.field.string == Sheet.example + "き")
        try it.type("|")
        it.pass(5)
        #expect(it.shows(Sheet.again))
        try it.type("kono>|")
        for key in "arigatougozaimasu" {
            it.pass(1)
            try it.type(String(key))
        }
        #expect(it.turns == 0 && it.field.string == Sheet.example + "ありがとうございます")
        it.pass(5)
        #expect(it.turns == 1)
    }

    @Test func oneReturnTooMany() throws {
        let it = Practice()
        try it.type(Sheet.sentence.keys + " ||")
        #expect(it.field.text == Sheet.example && it.turns == 0)
        it.pass(3)
        #expect(it.shows(Sheet.again))
        try it.type("||")
        it.pass(5)
        #expect(it.shows(Sheet.again) && it.turns == 0)
        try it.type("kono>|||")
        it.pass(3)
        #expect(it.turns == 1)
    }

    /// A key counts by what it has done.
    @Test func keysThatDoNothing() throws {
        let it = Practice()
        try it.type("|> ")
        #expect(it.used == [])
        it.pass(10)
        #expect(it.shows(Sheet.sentence))
        // Space turns to the next choice here.
        try it.type("arigat> ")
        #expect(it.used == [.tab] && it.wanted == [.space])
        try it.press("\u{1B}", 53)
        try it.press("\u{F701}", 125)
        #expect(it.used == [.tab])
    }

    @Test func nothingOfTheHistoryAndNothingForIt() async throws {
        let it = Practice(), desk = it.desk
        try await desk.register("めーる", "hanako@example.com")
        try desk.type("konotegamihahimitsudesu ")
        try desk.enter()
        await desk.store.flush()
        let count = desk.store.count
        #expect(desk.field.text == "この手紙は秘密です" && count > 0)
        try desk.type("kono")
        #expect(await it.choices().contains("この手紙は秘密です"))
        try desk.press(53)
        desk.typing.deactivate()

        try it.type("kono")
        var choices = await it.choices()
        #expect(!choices.isEmpty && !choices.contains("この手紙は秘密です"))
        try it.press("\u{1B}", 53)
        // What the person has registered is their own way to write.
        try it.type("me-ru |")
        #expect(it.field.text == "hanako@example.com")
        try it.type(Sheet.sentence.keys + " |")
        it.pass(5)
        try it.type("kono")
        choices = await it.choices()
        #expect(choices.first == Sheet.example && !choices.contains("この手紙は秘密です"))
        try it.type(">|")
        await desk.store.flush()
        #expect(desk.store.count == count)
        // It is not known elsewhere.
        try desk.type("kono")
        choices = await it.choices()
        #expect(choices.contains("この手紙は秘密です") && !choices.contains(Sheet.example))
    }

    /// It is the same for everybody, whatever they have set.
    @Test func theSettingsAreLeftOut() throws {
        let it = Practice(), preferences = it.desk.preferences
        (preferences.suggests, preferences.findsEnglish, preferences.recordsHistory) = (false, false, false)
        preferences.fullWidthSymbols = !preferences.fullWidthSymbols
        try it.type(Sheet.sentence.keys + " |")
        #expect(it.field.text == Sheet.example)
        it.pass(3)
        try it.type("kono>|")
        #expect(it.field.text == Sheet.example)
    }

    /// Another program may have asked for a password at the same time.
    @Test func whileAPasswordIsTyped() async throws {
        let it = Practice()
        for isSecure in [true, false] {
            it.desk.isSecure = isSecure
            try it.type("himitsunokotoba |")
            it.desk.isSecure = false
            it.pass(5)
            try it.type("himi")
            #expect(await it.choices().contains("秘密の言葉") == !isSecure)
            try it.press("\u{1B}", 53)
            it.pass(5)
        }
    }

    @Test func undoAfterwards() throws {
        let it = Practice()
        try it.type(Sheet.sentence.keys + " |")
        it.pass(3)
        #expect(it.field.string == "")
        for _ in 0..<3 { it.field.undoManager?.undo() }
        for _ in 0..<3 { it.field.undoManager?.redo() }
        it.field.text = ""
        try it.type("kono>|")
        #expect(it.field.text == Sheet.example)
    }

    /// Whoever listens hears what is next, and turns the page alone.
    @Test func voiceOver() throws {
        let it = Practice(speaks: true)
        try it.type(Sheet.sentence.keys + " |")
        it.pass(3)
        #expect(it.said == ["一度書いた文は、途中まで打って tab。例：この"])
        try it.type("kono>|")
        it.pass(10)
        try it.type("k")
        it.pass(10)
        #expect(it.said.count == 2 && it.said.last?.contains("「次へ」") == true && it.turns == 0)
    }

    /// The faint text stands exactly where the typed one will.
    @Test func theTextDoesNotJump() throws {
        let it = Practice()
        let faint = try #require(it.window.contentView.flatMap { view($0, Sheet.example) })
        try it.type(Sheet.sentence.keys + " |")
        let layout = try #require(it.field.layoutManager), container = try #require(it.field.textContainer)
        layout.ensureLayout(for: container)
        #expect(abs(faint.attributedStringValue.size().width - layout.usedRect(for: container).width) < 0.5)
    }

    private func view(_ root: NSView, _ text: String) -> NSTextField? {
        if let label = root as? NSTextField, label.stringValue == text { return label }
        return root.subviews.lazy.compactMap { view($0, text) }.first
    }
}
