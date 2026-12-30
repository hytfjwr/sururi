import SururiCore
import Testing

@Suite struct UserWordTests {
    static let address = "東京都港区一丁目2-3"
    static let greeting = "いつもお世話になっております。\n中野です。"

    func word(_ reading: String, _ text: String, _ kind: UserWord.Kind = .word) -> UserWord {
        UserWord(reading: reading, text: text, kind: kind, time: 1_799_000_000)
    }

    func typist(_ words: UserWord..., settings: Settings = Settings()) throws -> Typist {
        let t = Typist(settings)
        t.session.past.user = try UserTable(words)
        return t
    }

    @Test func aWordFindsItsPlaceInASentence() throws {
        let t = try typist(word("へるみお", "Hermio"))
        t.type("watasihaherumiodesu<space>")
        #expect(t.segments == ["私は", "Hermioです"])
        t.type("<enter>")
        #expect(t.committed == "私はHermioです")
        #expect(try t.sentences() == ["私はHermioです"])
    }

    /// It stays as it was registered, whatever width the letters around it have.
    @Test func aWordKeepsItsWidths() throws {
        var settings = Settings()
        settings.width.digits = .full
        let t = try typist(word("すり", "Suri 2.0!"), settings: settings)
        t.type("suriwo3kai<space>")
        #expect(t.marked.hasPrefix("Suri 2.0!を") && t.marked.contains("３"))
        let whole = try typist(word("すり", "Suri 2.0!"), settings: settings)
        whole.type("suri<tab><enter>")
        #expect(whole.committed == "Suri 2.0!")
    }

    @Test func aTextIsTheFirstSuggestionForItsReading() throws {
        let t = try typist(word("じゅうしょ", Self.address, .text))
        t.type("zyuusyo")
        #expect(t.choices[0].text == Self.address && t.choices[0].isRegistered && t.next == 0)
        t.type("<tab><enter>")
        #expect(t.committed == Self.address)
        // It is in the dictionary and need not be in the history as well.
        #expect(t.rows.isEmpty)
    }

    @Test func aTextComesBehindTheWordWithItsReading() throws {
        let t = try typist(word("じゅうしょ", Self.address, .text))
        t.type("zyuusyo<space>")
        #expect(t.marked == "住所")
        t.type("<space>")
        #expect(t.marked == Self.address && t.choices[1].isRegistered)
        t.type("<enter>")
        #expect(t.committed == Self.address && t.rows.isEmpty)
        // In a longer input it is nothing.
        t.type("zyuusyoha<space><space>")
        #expect(!t.choices.contains { $0.text.contains("港区") })
    }

    /// A phrase of two, one that is shown already, and letters and marks that are.
    @Test(arguments: [("あさのごあいさつ", "asanogoaisatu"), ("いつもの", "itumono"), ("mail", "mail"), ("@@", "@@")])
    func aTextComesFirstWhereNoWordHasItsReading(reading: String, keys: String) throws {
        let t = try typist(word(reading, Self.greeting, .text))
        t.type(keys + "<space>")
        #expect(t.segments == ["いつもお世話になっております。…"])
        t.type("<enter>")
        #expect(t.committed == Self.greeting && t.marked.isEmpty && t.rows.isEmpty)
    }

    /// Some readings have an English word in their keys, here SEO.
    @Test(arguments: ["<tab>", "<space>"])
    func aReadingIsFoundThoughItsKeysLookEnglish(key: String) throws {
        let t = try typist(word("おせおせ", Self.greeting, .text))
        t.type("oseose")
        #expect(t.marked == "おSEOせ")
        t.type(key + "<enter>")
        #expect(t.committed == Self.greeting)
    }

    @Test(arguments: ["oseose", "seo"])
    func thereAreNoMoreThanFiveOfThem(keys: String) throws {
        let reading = keys == "seo" ? "せお" : "おせおせ"
        let t = Typist()
        t.session.past.user = try UserTable((1...12).map { UserWord(reading: reading, text: "定型文\($0)", kind: .text, time: 100 - $0) })
        t.type(keys)
        #expect(t.choices.prefix(5).map(\.text) == (1...5).map { "定型文\($0)" })
        #expect(t.choices.count(where: \.isRegistered) == 5 && t.choices.count <= 9)
        // A conversion has them all.
        t.type("<space><space>")
        #expect(t.choices.count(where: \.isRegistered) == 12)
    }

    /// The lines that come with the commit would move everything around the text while one is choosing.
    @Test func aLongTextIsShownInShort() throws {
        let long = String(repeating: "あ", count: 200)
        let t = try typist(word("なが", long, .text), word("みじか", "短い文。", .text))
        t.type("naga<tab>")
        #expect(t.marked == String(repeating: "あ", count: 60) + "…" && t.reply.marked.cursor == 61)
        t.type("<enter>mizika<tab>")
        #expect(t.committed == long && t.marked == "短い文。")
    }

    @Test(arguments: [("addr", 0), ("ty", 0), ("@@", 0), ("ADDR", 0)])
    func aReadingInLettersIsWhatIsTyped(keys: String, place: Int) throws {
        let t = try typist(word("addr", Self.address, .text), word("ty", "Thank you", .text), word("@@", "hanako@example.com"))
        let text = ["addr": Self.address, "ty": "Thank you", "@@": "hanako@example.com"][keys.lowercased()]!
        t.type(keys)
        #expect(t.choices[place].text == text && t.choices[place].isRegistered)
        t.type("<tab>")
        #expect(t.marked == text)
        // And without the suggestions.
        t.type("<esc><space><space>")
        #expect(t.choices.prefix(3).contains { $0.text == text })
    }

    @Test func aReadingThatHasBeenBegunIsSuggested() throws {
        let t = try typist(word("へるみおしゅうかい", "ヘルミオ集会"))
        t.type("herumi")
        #expect(t.choices.contains { $0.text == "ヘルミオ集会" && $0.isRegistered })
    }

    @Test func whatIsTakenOutIsGoneAtOnce() throws {
        let t = try typist(word("じゅうしょ", Self.address, .text), word("じゅうしょ", "寿署"))
        t.type("zyuusyo")
        #expect(t.choices[0].isRegistered && t.choices[1].isRegistered)
        t.session.past.user = try UserTable([word("じゅうしょ", "寿署")])
        t.type("<tab>")
        #expect(t.marked == "寿署" && !t.choices.contains { $0.text == Self.address })
        // What has been chosen is a part of the text by now.
        t.session.past.user = .empty
        t.type("<enter>")
        #expect(t.committed == "寿署")
    }

    @Test func nothingIsOfferedForAPassword() throws {
        let t = try typist(word("addr", Self.address, .text))
        t.session.isPrivate = true
        t.type("addr")
        #expect(t.isHidden)
        t.type("<space><space>")
        #expect(!t.choices.contains { $0.text == Self.address })
    }
}
