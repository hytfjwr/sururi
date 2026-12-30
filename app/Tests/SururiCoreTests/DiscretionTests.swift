@testable import SururiCore
import SururiEngine
import Testing

/// All passwords, numbers and addresses here are made up.
@Suite struct DiscretionTests {
    func judge(_ text: String) -> Discretion.Verdict { Discretion.judge(Array(text.utf8)) }

    @Test(arguments: [
        "今日は良い天気です", "きょうはいいてんき", "ありがとう！", "GitHub", "machine", "don't", "e-mail", "snake_case", "--force", "OK!", "Really?", "...",
        // Too short to be a password.
        "EC2", "s3", "k8s", "i18n", "log4j", "MP3", "R&D", "C++", "3D",
        // Numbers within a sentence.
        "2026年12月30日", "10時に集合", "15000円です", "10じにいく", "2つください", "これはEC2です", "それはS3にあります。", "これはiPhone15です", "電話は090-1234-5678です",
        "RTX4090を買った", "WH-1000XM5のレビュー", "バージョン2", "令和8", "ISO 8601の日付",
        // Addresses of pages, people and files.
        "https://example.com/2026/12/30", "http://localhost:3000/users", "192.168.0.1:8080/kanri", "hanako2@example.com", "h.satou+kaigi1@mail.example.co.jp",
        "~/Dev/v2/main2.swift", "main2.swift", "log2026.txt", "git@github.com:example/sururi2.git", "x86_64/lib2",
        "https://example.com/123456789012345", "IMG_20261230123456.png", "10時20分30秒から40分50秒まで",
    ])
    func remembered(text: String) { #expect(judge(text) == .plain) }

    @Test(arguments: [
        "1", "15", "0000", "829314", "８２９３１４", "3.14", "100%", "￥1,000", "2026-12-30", "14:55", "090-1234-5678",
        "hunter2", "Sakura2019", "Sakura2019!", "sakura-2019", "Pa55word", "abc123", "x7Kp29", "Ｐａ５５ｗｏｒｄ", "P@ssword", "pass#word", "hunter2.Ab", "a1b2c3@x",
        "Xy9$kQ2pw", "9」aB「x2c", "key 829314",
        // Letters that have become kana.
        "さくら2019", "さくら2019！", "たなか_0401", "たなか・0401", "はなこー1985", "2019さくら", "0401たなか！", "や4KCqDv", "uFY4SUゔ", "ふじさんYamada45", "ぴかchu^1525", "→2qwTy9",
    ])
    func doubtful(text: String) { #expect(judge(text) == .doubtful) }

    @Test(arguments: [
        "4111111111111111", "4111-1111-1111-1111", "４１１１１１１１１１１１１１１１", "123456789012", "1234-5678-9012", "番号は4111111111111111です",
        "4111111111111111。", "(4111111111111111)", "4111 1111 1111 1111", "番号は4111 1111 1111 1111です", "００００００００００００。", "123-456-789-012!",
        "Tr0ub4dor", "Ｔｒ０ｕｂ４ｄｏｒ", "鍵はa1b2c3d4e5です", "https://example.com/r/a1b2c3d4e5", "https://hanako:himitsu@example.com/", "postgres://app:himitsu@localhost/db",
    ])
    func secret(text: String) { #expect(judge(text) == .secret) }

    // MARK: What a session records

    /// What the person has typed is in the text all the same.
    @Test(arguments: ["829314", "4111111111111111", "Tr0ub4dor&3xyz", "kj7-Qp2vX9", "Sakura2019!", "sakura2019!", "tanaka0401", "0401tanaka", "hunter2"])
    func nothingIsRecordedOfAPassword(keys: String) {
        let t = Typist()
        t.type(keys + "<enter>")
        #expect(t.rows.isEmpty && !t.committed.isEmpty)
        // The next one begins a sentence of its own.
        t.type("<enter>ka<enter>")
        #expect(Record.read(t.rows).map(\.flags) == [2])
    }

    @Test func aNumberIsAPartOfItsSentence() throws {
        func sentences(_ keys: String) throws -> [String] {
            let t = Typist()
            t.type(keys)
            return try t.sentences()
        }
        #expect(try sentences("2026nen<space><enter>") == ["2026年"])
        #expect(try sentences("bangou<space><enter>829314<enter>desu<enter>") == ["番号829314です"])
        // One that comes first waits for the words.
        #expect(try sentences("2026<enter>nen<space><enter>") == ["2026年"])
        #expect(try sentences("3<enter><S-space>apples<enter>") == ["3 apples"])
        #expect(try sentences("iPhone<space>15<space>Pro<enter>") == ["iPhone 15 Pro"])
        // Without any it is gone, and so is the first of two.
        #expect(try sentences("2026<enter>").isEmpty)
        #expect(try sentences("2026.<enter>nen<space><enter>") == ["年"])
        #expect(try sentences("829314<enter>2026<enter>nen<space><enter>") == ["2026年"])
        #expect(try sentences("bangou<space><enter>4111111111111111<enter>desu<enter>") == ["番号", "です"])
        // Behind words it waits as well, for those that follow.
        #expect(try sentences("bangou<space><enter>829314<enter>") == ["番号"])
        #expect(try sentences("bangou<space><enter>0901234<enter>5678<enter>desu<enter>") == ["番号", "5678です"])
    }

    /// As it is printed on a card.
    @Test(arguments: ["", "<S-space>", "-"])
    func aLongNumberIsOneInPartsToo(between: String) throws {
        let t = Typist()
        t.type("bangouha<enter>" + ["4111", "1111", "1111", "1111"].joined(separator: "<enter>" + between) + "<enter>desu<enter>")
        #expect(t.committed.filter(\.isNumber).count == 16)
        #expect(try t.sentences() == ["ばんごうは", "です"])
    }

    @Test func aNumberDoesNotWaitForAnotherField() throws {
        let t = Typist()
        t.type("829314<enter>")
        t.session.breakContext()
        t.type("yamada<space><enter>")
        #expect(try t.sentences() == ["山田"])

        let slow = Typist()
        slow.type("829314<enter>")
        slow.clock.time += 61
        slow.type("yamada<space><enter>")
        #expect(try slow.sentences() == ["山田"])

        let paused = Typist()
        paused.type("829314<enter>")
        paused.session.records = false
        paused.type("ka<enter>")
        paused.session.records = true
        paused.type("yamada<space><enter>")
        #expect(try paused.sentences() == ["山田"])
    }

    /// As people make them up: a name or a word, a number, and perhaps a mark.
    @Test func thousandsOfPasswords() {
        var random = Seeded(state: 1)
        let names = ["sakura", "tanaka", "hanako", "yamada", "suzuki", "pochi", "nekoneko", "ichiro", "momoko", "fujisan", "kyoto", "pikachu"]
        let words = ["password", "summer", "dragon", "monkey", "sunshine", "coffee", "welcome", "orange", "Secret", "Flower"]
        func pick<T>(_ from: [T]) -> T { from.randomElement(using: &random)! }
        func number(_ digits: Int) -> String { (0..<digits).map { _ in String(Int.random(in: 0..<10, using: &random)) }.joined() }
        for _ in 0..<400 {
            let name = pick(names), word = pick(words), mark = pick(["", "!", "?", "#", "$", "%", "&", "*", "+", "=", "@"])
            for password in [name + number(pick([1, 2, 4])) + mark, word + number(pick([1, 2, 3, 4])) + mark, number(4) + name + mark, name + pick(names) + number(2), number(6)] {
                let t = Typist()
                t.type(password + "<enter>")
                #expect(t.rows.isEmpty, "\(password) → \(t.committed)")
            }
        }
    }

    // MARK: What comes from an older history

    /// A history as it was before there was this rule.
    func remember(_ texts: [String], in t: Typist) throws {
        var rows: [UInt8] = []
        for text in texts {
            let reading = text.unicodeScalars.flatMap { $0.isASCII ? [UInt8(ascii: $0)] : Kana.encode(String($0)) ?? Array("!".utf8) }
            rows += Records.rows([Segment(reading: reading, text: Array(text.utf8))], time: t.clock.time, flags: 0)
        }
        t.session.past.recent = try HistoryIndex.empty.adding(rows)
    }

    @Test(arguments: ["4", "41", "8", "T", "Tr", "Tr0", "k", "kj", "sa", "saku", "ta"])
    func anOldPasswordDoesNotComeUp(keys: String) throws {
        let t = Typist()
        let old = ["4111111111111111", "829314", "Tr0ub4dor&3xyz", "kj7-Qp2vX9", "さくら2019！", "たなか0401"]
        try remember(old, in: t)
        for key in keys {
            t.type(String(key))
            #expect(!t.choices.contains { old.contains($0.text) }, "\(t.choices.map(\.text))")
        }
    }

    /// Nor behind other words.
    @Test(arguments: ["kyouhahu", "kyouhahun", "bangouha8", "bangouha82", "korewaTr", "koreha41", "asitanosa"])
    func norBehindOtherWords(keys: String) throws {
        let old = ["4111111111111111", "829314", "Tr0ub4dor&3xyz", "hunter2", "さくら2019！"]
        let t = Typist()
        try remember(old, in: t)
        t.type(keys)
        #expect(!t.choices.contains { choice in old.contains { choice.text.hasSuffix($0) } }, "\(t.choices.map(\.text))")
    }

    /// Not even in place of one with a slip in it.
    @Test func norAsACorrection() throws {
        let t = Typist()
        try remember(["Tr0ub4dor&3xyz", "829314"], in: t)
        t.type("Tr0ub4sor&3x")
        #expect(!t.choices.contains { $0.text.contains("Tr0ub4dor") })
        t.type("<esc><esc>829324")
        #expect(!t.choices.contains { $0.text == "829314" })
    }

    @Test func theRestStillComes() throws {
        let t = Typist()
        try remember(["https://example.com/v2", "GitHub", "ありがとう"], in: t)
        for (keys, text) in [("https", "https://example.com/v2"), ("GitH", "GitHub"), ("ariga", "ありがとう")] {
            t.type(keys)
            #expect(t.choices.contains { $0.text == text && $0.isUsed }, "\(keys): \(t.choices.map(\.text))")
            t.type("<esc><esc>")
        }
    }

    /// Whoever registers a number wants it back.
    @Test func whatIsRegisteredStillComes() throws {
        let t = Typist()
        t.session.past.user = try UserTable([UserWord(reading: "でんわ", text: "090-1234-5678", kind: .text, time: 1)])
        t.type("denwa")
        #expect(t.choices.contains { $0.text == "090-1234-5678" && $0.isRegistered })
    }
}
