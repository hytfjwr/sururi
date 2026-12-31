import AppKit
import SururiCore
import SururiEngine
import Testing
@testable import SururiStore
@testable import SururiUI

@Suite struct WordRulesTests {
    @Test(arguments: [
        ("するり", "Sururi"), ("きさらぎ", "如月"), ("おりはらこうえん", "折原公園"), ("ばーじょん", "GPT-5"), ("しーぷらす", "C++"),
        ("えーてぃー", "AT&T"), ("やまだはなこ", "山田 花子"), ("さーばー", "サーバー"), ("github", "GitHub"), ("まるいち", "一"),
        ("おせわになっております", "お世話になっております"), ("いふぉん", "iPhone 17"),
    ])
    func namesFitIntoSentences(_ reading: String, _ text: String) {
        #expect(WordRules.kind(reading: reading, text: text) == .word)
    }

    @Test(arguments: [
        ("めあど", "hanako@example.com"), ("でんわ", "03-1234-5678"), ("でんわ", "+81 3 1234 5678"), ("じゅうしょ", "東京都架空町1-2-3"),
        ("ゆうびん", "〒100-0000"), ("さいと", "https://example.com"), ("かお", "(^_^)"), ("えがお", "😀"), ("やじるし", "→"),
        ("よろ", "よろしくお願いします"), ("おせわ", "いつもお世話になっております。"), ("おせわになっております", "お世話になっております。"),
        ("addr", "Example Street"), ("めも", "一行目\n二行目"), ("ながい", String(repeating: "あ", count: 21)), ("から", ""),
    ])
    func whatIsNoNameStandsAlone(_ reading: String, _ text: String) {
        #expect(WordRules.kind(reading: reading, text: text) == .text)
    }

    @Test func linesComeBackAsTheyWere() {
        let words = [
            UserWord(reading: "するり", text: "Sururi", kind: .text, time: 5),
            UserWord(reading: "おせわ", text: "一行目\n\t二行目\\n\\", kind: .text, time: 5),
            // A voice mark on its own joins the letter in front of it.
            UserWord(reading: "だくてん", text: "か\n\u{3099}\t\u{3099}\\\u{3099}", kind: .text, time: 5),
            UserWord(reading: "addr", text: "住所", kind: .word, time: 5),
        ]
        let lines = WordLines.write(words)
        #expect(lines.split(separator: "\n").count == 4)
        #expect(WordLines.read(lines, time: 5) == words)
    }

    /// Lists of other input methods: a head, kinds of their own, and more columns.
    @Test func listsOfOthers() {
        let list = """
            !Example Dictionary\r
            # よみ\t単語\t品詞\r
            ヤマダ\t山田\t姓\tメモ\r
            めあど\thanako@example.com\t短縮よみ\r
            ばす\tC:\\new\t名詞\r
            だめ\t駄目\t抑制単語\r
            漢字\t漢字\t名詞\r
            よみだけ\r
            から\t\t名詞\r
            ふたつ\t二つ
            """
        let words = WordLines.read(list, time: 9)
        #expect(words.map(\.reading) == ["やまだ", "めあど", "ばす", "ふたつ"])
        #expect(words.map(\.text) == ["山田", "hanako@example.com", "C:\\new", "二つ"])
        #expect(words.map(\.kind) == [.word, .text, .text, .word] && words.allSatisfy { $0.time == 9 })
        #expect(WordLines.read("ただの文です。\nもう一行", time: 9).isEmpty && WordLines.read("", time: 9).isEmpty)
    }

    /// Some lists begin with a mark that is not seen, and one from elsewhere may hide more.
    @Test func whatIsHiddenInAList() {
        let list = "\u{FEFF}やまだ\t山田\t名詞\r\nきど\t木\u{202E}戸\u{1B}[2J\t名詞\r\nけす\trm\\n\u{7}\t定型文\r\n"
        let words = WordLines.read(list, time: 9)
        #expect(words.map(\.reading) == ["やまだ", "きど", "けす"] && words.map(\.text) == ["山田", "木戸[2J", "rm\n"])
    }
}

/// Nothing here puts a window on the screen.
@MainActor
@Suite struct WordEditorTests {
    @MainActor
    final class Sheet {
        let desk: Desk
        let window: PreferenceWindow
        let editor: WordEditor
        var done: [UserWord] = []
        var closed = 0

        init(_ desk: Desk = Desk(), changing old: UserWord? = nil, text: String = "") async throws {
            self.desk = desk
            try await wait { desk.words.isLoaded }
            editor = WordEditor(desk.method, changing: old, text: text)
            window = PreferenceWindow(contentViewController: editor)
            window.isReleasedWhenClosed = false
            editor.onDone = { [unowned self] in done.append($0) }
            window.onClose = { [unowned self] in closed += 1 }
            window.makeFirstResponder(editor.reading)
        }

        func type(_ text: String, into field: OwnField) throws {
            window.makeFirstResponder(field)
            for c in text { field.keyDown(with: try keyEvent(String(c), code: c == " " ? 49 : 0)) }
        }

        func enter(_ field: OwnField, _ flags: NSEvent.ModifierFlags = []) throws {
            field.keyDown(with: try keyEvent("\r", code: 36, flags))
        }
    }

    @Test func aWordIsRegisteredWithTheKeysAlone() async throws {
        let sheet = try await Sheet()
        let editor = sheet.editor
        #expect(!editor.confirm.isEnabled && editor.problem == .empty && editor.kind.selected == 0)
        try sheet.type("kisaragi", into: editor.reading)
        editor.reading.keyDown(with: try keyEvent("\t", code: 48))
        #expect(sheet.window.firstResponder === editor.text)
        try sheet.type("kisaragi ", into: editor.text)
        #expect(editor.confirm.isEnabled)
        let text = editor.text.string
        try sheet.enter(editor.text)
        #expect(sheet.closed == 0 && editor.text.text == text)
        try sheet.enter(editor.text)
        #expect(sheet.closed == 1 && sheet.done.map(\.reading) == ["きさらぎ"] && sheet.done.map(\.text) == [text])
        #expect(sheet.desk.words.words == sheet.done && sheet.done[0].kind == .word)
        #expect(!sheet.desk.words.table.find(Kana.encode("きさらぎ")!).isEmpty)
    }

    /// What has not been committed when the button is clicked counts too.
    @Test func theButtonTakesWhatIsBeingTyped() async throws {
        let sheet = try await Sheet()
        sheet.editor.text.take("如月")
        try sheet.type("kisaragi", into: sheet.editor.reading)
        sheet.editor.confirm.performClick(nil)
        #expect(sheet.desk.words.words.map(\.reading) == ["きさらぎ"] && sheet.closed == 1)
    }

    /// A text that was copied from a page may have something in it that nobody sees.
    @Test func whatIsHiddenInACopiedText() async throws {
        let sheet = try await Sheet()
        try sheet.type("jyuusyo", into: sheet.editor.reading)
        sheet.editor.text.take("東京都\u{200B}架空町\u{202E}\r\n1-2-3")
        #expect(sheet.editor.confirm.isEnabled && sheet.editor.problem == nil)
        sheet.editor.confirm.performClick(nil)
        #expect(sheet.desk.words.words.map(\.text) == ["東京都架空町\n1-2-3"] && sheet.closed == 1)
    }

    @Test func theKindIsGuessedUntilItIsChosen() async throws {
        let sheet = try await Sheet()
        let editor = sheet.editor
        try sheet.type("meado", into: editor.reading)
        editor.text.take("hanako@example.com")
        #expect(editor.kind.selected == 1 && editor.note.stringValue.contains("よみだけ"))
        editor.text.text = "花子"
        editor.update()
        #expect(editor.kind.selected == 0)
        editor.kind.tiles[1].performClick(nil)
        editor.text.text = "花"
        editor.update()
        #expect(editor.kind.selected == 1)
    }

    @Test func returnBeginsALineInATextOnly() async throws {
        let sheet = try await Sheet()
        let editor = sheet.editor
        try sheet.type("osewa", into: editor.reading)
        editor.text.take("いつもお世話になっております。")
        sheet.window.makeFirstResponder(editor.text)
        try sheet.enter(editor.text)
        editor.text.take("山田です。")
        #expect(sheet.closed == 0 && editor.text.text == "いつもお世話になっております。\n山田です。")
        #expect(editor.view.performKeyEquivalent(with: try keyEvent("\r", code: 36, .command)))
        #expect(sheet.closed == 1 && sheet.done.map(\.kind) == [.text] && sheet.done[0].text.contains("\n"))
    }

    /// A pasted text keeps its lines although a word would have been guessed before.
    @Test func pastedLinesMakeAText() async throws {
        let sheet = try await Sheet()
        sheet.editor.text.take("一行目\n二行目")
        #expect(sheet.editor.text.text == "一行目\n二行目" && sheet.editor.kind.selected == 1)
        sheet.editor.kind.tiles[0].performClick(nil)
        try sheet.type("memo", into: sheet.editor.reading)
        #expect(sheet.editor.problem == .lines && !sheet.editor.confirm.isEnabled)
        #expect(sheet.editor.note.stringValue.contains("改行"))
    }

    @Test func whatCannotBeRegistered() async throws {
        let sheet = try await Sheet(text: "如月")
        let editor = sheet.editor
        func problem(_ reading: String, _ text: String = "如月") -> WordEditor.Problem? {
            editor.reading.text = reading
            editor.text.text = text
            editor.update()
            return editor.problem
        }
        #expect(problem("") == .empty && problem("  ") == .empty && problem("きさらぎ", "") == .empty && problem("きさらぎ", " \n") == .empty)
        #expect(problem("漢字") == .reading && problem(String(repeating: "あ", count: 61)) == .long)
        #expect(problem("きさらぎ", String(repeating: "あ", count: 1400)) == .long)
        #expect(problem("キサラギ") == nil && editor.word.reading == "きさらぎ" && editor.confirm.isEnabled)
        editor.reading.text = "漢字"
        editor.finish()
        #expect(sheet.closed == 0 && sheet.desk.words.words.isEmpty && sheet.window.firstResponder === editor.reading)
    }

    /// Blanks around a word come from selecting it.
    @Test func blanksAroundAWord() async throws {
        let sheet = try await Sheet(text: " 如月\n")
        try sheet.type("kisaragi", into: sheet.editor.reading)
        #expect(sheet.editor.kind.selected == 0 && sheet.editor.word.text == "如月")
        sheet.editor.kind.tiles[1].performClick(nil)
        #expect(sheet.editor.word.text == " 如月\n")
    }

    @Test func changingAWord() async throws {
        let desk = Desk()
        try await desk.register("きさらぎ", "如月")
        let old = desk.words.words[0]
        let sheet = try await Sheet(desk, changing: old)
        #expect(sheet.editor.reading.text == "きさらぎ" && sheet.editor.text.text == "如月" && sheet.editor.confirm.title == "変更")
        sheet.editor.text.text = "衣更着"
        sheet.editor.update()
        sheet.editor.confirm.performClick(nil)
        #expect(desk.words.words.map(\.text) == ["衣更着"] && sheet.closed == 1)
    }

    @Test func cancelling() async throws {
        let sheet = try await Sheet(text: "如月")
        try sheet.type("kisaragi", into: sheet.editor.reading)
        sheet.editor.cancel.performClick(nil)
        #expect(sheet.closed == 1 && sheet.desk.words.words.isEmpty && sheet.done.isEmpty)
    }

    @Test func fromTheMenuWithWhatIsSelected() async throws {
        let desk = Desk()
        var shown: [PreferenceWindow] = []
        desk.method.present = { shown.append($0) }
        try await wait { desk.words.isLoaded }
        desk.field.selection = "折原公園"
        try desk.type("ka")
        desk.typing.registerWord()
        // What was being typed is finished first.
        #expect(desk.field.text == "か" && shown.count == 1 && shown[0].title == "単語を登録")
        let editor = try #require(shown[0].contentViewController as? WordEditor)
        #expect(editor.text.text == "折原公園" && editor.reading.text.isEmpty)

        // A password is not to be read, even if somebody asks for the window.
        desk.isSecure = true
        desk.typing.registerWord()
        let second = try #require(shown.last?.contentViewController as? WordEditor)
        #expect(shown.count == 2 && second.text.text.isEmpty)
        shown.forEach { $0.close() }
    }
}

@MainActor
@Suite struct RegisteredWordTests {
    @Test func whatIsRegisteredIsOfferedAtOnce() async throws {
        let desk = Desk()
        try await desk.register("めあど", "hanako@example.com", .text)
        try desk.type("meado")
        await desk.settle()
        #expect(desk.choices.texts.first == "hanako@example.com")
        // It goes from the choices that are shown when it is deleted.
        desk.words.remove(Set(desk.words.words))
        desk.choices.onPick(0)
        #expect(desk.field.text.isEmpty)
        try desk.enter()
        #expect(desk.field.text == "めあど")
    }

    @Test func aNameFindsItsPlace() async throws {
        let desk = Desk()
        try await desk.register("おりはらこうえん", "折原公園")
        try desk.type("oriharakouendeau ")
        try desk.enter()
        #expect(desk.field.text.hasPrefix("折原公園で"))
    }

    /// Nothing of the person's shows where a password is typed.
    @Test func notWithPasswords() async throws {
        let desk = Desk()
        try await desk.register("めあど", "hanako@example.com", .text)
        desk.isSecure = true
        try desk.type("meado")
        await desk.settle()
        #expect(!desk.choices.isOpen || !desk.choices.texts.contains("hanako@example.com"))
    }

    /// Right after an update the old process may still have its windows open.
    @Test func whatAnotherProcessRegistersIsThereWithTheNextFocus() async throws {
        let desk = Desk()
        try await desk.register("きさらぎ", "如月")
        await desk.words.close()
        let other = WordStore(file: desk.folder.appending(path: "words"), sealer: OpenSealer())
        other.start()
        try await wait { other.isLoaded }
        other.put(UserWord(reading: "めあど", text: "hanako@example.com", kind: .text, time: 1_800_000_000))
        await other.close()

        desk.typing.activate()
        try await wait { desk.words.words.count == 2 }
        try desk.type("meado")
        await desk.settle()
        #expect(desk.choices.texts.first == "hanako@example.com")
    }

    @Test func theEndWaitsForTheFile() async throws {
        let desk = Desk()
        try await desk.register("きさらぎ", "如月")
        await desk.method.finish()
        let next = WordStore(file: desk.folder.appending(path: "words"), sealer: OpenSealer())
        next.start()
        try await wait { next.isLoaded }
        #expect(next.words.map(\.text) == ["如月"])
    }
}
