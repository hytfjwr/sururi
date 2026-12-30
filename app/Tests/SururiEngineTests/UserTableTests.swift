import Testing
@testable import SururiEngine

@Suite struct UserTableTests {
    let now: UInt32 = 1_800_000_000

    func word(_ reading: String, _ text: String, _ kind: UserWord.Kind = .word, ago: UInt32 = 0) -> UserWord {
        UserWord(reading: reading, text: text, kind: kind, time: now - ago)
    }

    func find(_ table: UserTable, _ reading: String) -> [String] {
        table.find(Kana.encode(reading)!).map { String(decoding: $0.text, as: UTF8.self) }
    }

    @Test(arguments: [
        ("するり", "するり"), ("スルリ", "するり"), ("ｽﾙﾘ", "するり"), (" とう きょう\n", "とうきょう"), ("ヴァイオリン", "ゔぁいおりん"),
        ("らーめん", "らーめん"), ("ＡＤＤＲ", "addr"), ("Addr", "addr"), ("＠＠", "@@"), ("か゛", nil), ("東京", nil), ("", nil), ("　", nil),
        ("é", nil), (String(repeating: "あ", count: 60), String(repeating: "あ", count: 60)), (String(repeating: "あ", count: 61), nil),
    ])
    func readingsAreMadeAlike(given: String, reading: String?) {
        #expect(UserWord.normalized(given) == reading)
    }

    @Test func onlyWhatFitsCanBeRegistered() {
        #expect(word("するり", "Sururi").isValid)
        #expect(!word("スルリ", "Sururi").isValid && !word("", "Sururi").isValid && !word("するり", "").isValid)
        #expect(word("め", String(repeating: "a", count: 255)).isValid && !word("め", String(repeating: "a", count: 256)).isValid)
        #expect(word("め", String(repeating: "a", count: 256), .text).isValid)
        #expect(!word("め", String(repeating: "a", count: UserWord.maxText + 1), .text).isValid)
        #expect(word("め", "一\n二", .text).isValid && !word("め", "一\n二").isValid && !word("め", "一\r\n二").isValid)
    }

    /// What nobody can see could make a text look like another one, or do something where it is written.
    @Test func whatNobodySeesIsLeftOut() {
        for hidden in ["\u{0}", "\u{7}", "\u{8}", "\u{1B}", "\u{7F}", "\u{9B}", "\u{200B}", "\u{202E}", "\u{2066}", "\u{FEFF}"] {
            #expect(UserWord.cleaned("a\(hidden)b") == "ab" && !word("め", "a\(hidden)b", .text).isValid, "\(hidden.unicodeScalars)")
        }
        #expect(UserWord.cleaned("一\r\n二\r三\u{2028}四\u{85}五\n") == "一\n二\n三\n四\n五\n")
        // Some signs are joined by one that is not seen either.
        for text in ["一\n\t二", "👨‍👩‍👧", "葛󠄀", "か゛", "é", "", "שלום"] {
            #expect(UserWord.cleaned(text) == text && (text.isEmpty || word("め", text, .text).isValid), "\(text)")
        }
    }

    @Test func theNewestOfAReadingComesFirst() throws {
        let table = try UserTable([
            word("はし", "橋本", ago: 5), word("い", "胃"), word("はし", "波志"), word("はしる", "走"), word("はし", "HASHI", .text, ago: 9),
            word("ハシ", "no"), word("rust", "Rust言語"),
        ])
        #expect(find(table, "はし") == ["波志", "橋本", "HASHI"])
        #expect(table.find(Kana.encode("はし")!).map(\.kind) == [.word, .word, .text])
        #expect(find(table, "RUST") == ["Rust言語"] && find(table, "い") == ["胃"] && find(table, "はしる") == ["走"])
        for none in ["は", "はしるよ", "ん", "a", ""] { #expect(find(table, none).isEmpty) }
        // Of the same moment, the one that was registered later.
        #expect(find(try UserTable([word("はし", "一"), word("はし", "二")]), "はし") == ["二", "一"])
    }

    @Test func nothingRegistered() throws {
        for table in [UserTable.empty, try UserTable([]), try UserTable([word("東京", "x")])] {
            #expect(find(table, "はし").isEmpty)
            let past = Past(main: .empty, recent: .empty, user: table)
            #expect(try dictionary.convert(Kana.encode("はし")!, past: past, now: now)[0].candidates[0].isRegistered == false)
        }
    }

    @Test func theEngineReadsIt() throws {
        let table = try UserTable([word("へるみお", "Hermio"), word("めあど", "hanako@example.com", .text)])
        let past = Past(main: .empty, recent: .empty, user: table)
        let phrases = try dictionary.convert(Kana.encode("わたしはへるみおです")!, past: past, now: now)
        #expect(phrases.map { $0.candidates[0].string } == ["私は", "Hermioです"])
        #expect(phrases[1].candidates[0].isRegistered && !phrases[1].candidates[0].standsAlone && !phrases[0].candidates[0].isRegistered)
        let typed = Array("meado".utf8)
        let list = try dictionary.predict(Kana.encode("めあど")!, state: 0, typed: typed, spans: [2, 1, 2], past: past, now: now)
        #expect(list[0].string == "hanako@example.com" && list[0].isRegistered && list[0].standsAlone)
        #expect(list[0].reading == Kana.encode("めあど")!)
    }

    /// As many as a person may ever have. The order of their readings is that of the engine.
    @Test func manyWords() throws {
        let kana = Array("あいうえおかきくけこさしすせそん")
        let words = (0..<10_000).map { (i: Int) -> UserWord in
            let reading: [Character] = [kana[i % 16], kana[i / 16 % 16], kana[i / 256 % 16], kana[i / 4096]]
            return word(String(reading), "語\(i)")
        }
        let table = try UserTable(words)
        for i in stride(from: 0, to: 10_000, by: 97) { #expect(find(table, words[i].reading) == ["語\(i)"]) }
    }
}
