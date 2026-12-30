import Foundation
@testable import SururiCore
import Testing

/// Sentences that mix both languages, typed key by key as a person does. How well they are told apart
/// on a larger scale is measured by tools/check-quality.sh.
@Suite struct MixedTextTests {
    struct Sentence {
        var keys: String
        /// The reading with its English words.
        var reading: String
        var words: [String]
    }

    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../engine").standardizedFileURL

    static func lines(_ path: String) -> [[String]] {
        let text = try! String(contentsOf: folder.appending(path: path), encoding: .utf8)
        return text.split(separator: "\n").filter { !$0.hasPrefix("#") }.map {
            $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        }
    }

    static func sentences(_ path: String) -> [Sentence] {
        lines(path).map { fields in
            let parts = fields[1].split(separator: "|").map(String.init)
            return Sentence(
                keys: parts.map { isEnglish($0) ? $0 : romaji($0) }.joined(), reading: parts.joined(),
                words: parts.filter(isEnglish))
        }
    }

    static func isEnglish(_ part: String) -> Bool { part.contains { $0.isASCII && $0.isLetter } }

    /// The keys of a reading.
    static func romaji(_ kana: String) -> String {
        // Full-width marks are typed as the half-width ones.
        let plain = String(String.UnicodeScalarView(kana.unicodeScalars.map {
            (0xFF01...0xFF5E).contains($0.value) ? UnicodeScalar($0.value - 0xFEE0)! : $0
        }))
        let codes = Kana.encode(plain)!
        var keys: [UInt8] = []
        var isDoubled = false
        var i = 0
        while i < codes.count {
            if codes[i] == Kana.code("っ") && i + 1 < codes.count {
                isDoubled = true
                i += 1
                continue
            }
            // Two kana that are typed together, or one.
            let pair = i + 1 < codes.count ? spellings[Array(codes[i...i + 1])] : nil
            let spelled = pair ?? dictionary.spelling(codes[i])
            if isDoubled { keys.append(spelled[0]) }
            isDoubled = false
            keys += spelled
            i += pair == nil ? 1 : 2
        }
        return String(decoding: keys, as: UTF8.self)
    }

    private static let spellings: [[UInt8]: [UInt8]] = {
        var out: [[UInt8]: [UInt8]] = [:]
        for first in "kstnhmrgzdbp" {
            for last in ["ya", "yu", "yo"] {
                let keys = Array("\(first)\(last)".utf8)
                var state: UInt8 = 0
                var codes: [UInt8] = []
                for key in keys {
                    let step = dictionary.step(state, key)
                    state = step.state
                    codes += step.codes
                }
                if codes.count == 2 { out[codes] = keys }
            }
        }
        return out
    }()

    /// What is shown, with the letters small and everything half width, to be compared.
    static func plain(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map {
            (0xFF01...0xFF5E).contains($0.value) ? UnicodeScalar($0.value - 0xFEE0)! : ["’": "'", "”": "\""][$0] ?? $0
        })).lowercased()
    }

    @Test(arguments: ["bench/data/mixed-tune.tsv", "bench/data/mixed-held.tsv"])
    func sentencesAreReadAsMeant(path: String) {
        let all = Self.sentences(path)
        var good = 0
        for sentence in all {
            let t = Typist()
            for key in sentence.keys.utf8 { t.press(KeyPress(.character(key))) }
            if Self.plain(t.committed + t.marked) == Self.plain(sentence.reading) { good += 1 }
            // Whatever it was read as, nothing is lost on the way to the text.
            t.type("<space><enter>")
            #expect(t.marked.isEmpty && !t.committed.isEmpty)
        }
        #expect(all.count > 390 && Double(good) >= 0.9 * Double(all.count), "\(good) of \(all.count)")
    }

    /// Typed without capitals, the names come out as they are properly written.
    @Test func namesGetTheirCapitals() {
        var good = 0
        var total = 0
        for sentence in Self.sentences("bench/data/mixed-tune.tsv") {
            let t = Typist()
            for key in sentence.keys.lowercased().utf8 { t.press(KeyPress(.character(key))) }
            t.type("<space><enter>")
            for word in sentence.words where word.contains(where: \.isUppercase) {
                total += 1
                if t.committed.contains(word) { good += 1 }
            }
        }
        #expect(Double(good) >= 0.8 * Double(total), "\(good) of \(total)")
    }

    /// A name is there in one piece as soon as it is typed, and not a shorter word with kana behind it,
    /// such as Astら.
    @Test(arguments: [
        "Astra", "Atlassian", "Cloudera", "Colima", "Stallman", "Nushell", "Kubernetes", "Todoist", "Backend", "Frontend",
        "Refactoring", "Schwarzenegger", "Photosynthesis", "GKE", "freedom", "iostat",
    ])
    func namesStayWhole(name: String) {
        for (front, shown) in [("", ""), ("kono", "この"), ("kinou", "きのう")] {
            let t = Typist()
            type(front + name, into: t)
            #expect(t.marked == shown + name)
            t.type("<enter>")
            #expect(t.committed == shown + name)
            let u = Typist()
            type(front + name + "wotukau", into: u)
            #expect(u.marked == shown + name + "をつかう")
        }
        // In small letters it is known as well.
        let t = Typist()
        type("kono\(name.lowercased())wotukau", into: t)
        #expect(Self.plain(t.marked) == Self.plain("この\(name)をつかう"))
    }

    /// What is a name somewhere in the world is still Japanese.
    @Test(arguments: [
        ("hakama", "はかま"), ("tanaka", "たなか"), ("sakanawotaberu", "さかなをたべる"), ("yabaiyo", "やばいよ"), ("tokeiwomiru", "とけいをみる"),
        ("kimitoboku", "きみとぼく"), ("kanbanwotateru", "かんばんをたてる"), ("ime-ji", "いめーじ"), ("repo-to", "れぽーと"),
    ])
    func japaneseStaysJapanese(keys: String, kana: String) {
        let t = Typist()
        type(keys, into: t)
        t.type("<enter>")
        #expect(t.committed == kana)
    }

    // MARK: Editing

    static let words = lines("tools/english.tsv").map { $0[0].filter { $0 != " " } }
    static let kana = [
        "kono", "wo", "de", "ha", "nihongo", "kaite", "tukau", "sinnyou", "gakkou", "ko-hi-", "kyou", "ga", "n", "nn", "x", "1",
        "2.5", "-", ",", ".", "(", ")", "!",
    ]

    /// Some words of both languages without anything between them.
    static func text(_ random: inout Seeded, parts: Int) -> String {
        (0..<parts).map { _ in
            Bool.random(using: &random) ? words.randomElement(using: &random)! : kana.randomElement(using: &random)!
        }.joined()
    }

    func type(_ keys: String, into t: Typist) { for key in keys.utf8 { t.press(KeyPress(.character(key))) } }

    /// Going through a text changes nothing in it, but for keys that were still waiting.
    @Test(arguments: seeds(from: 1))
    func movingChangesNothing(seed: UInt64) {
        var random = Seeded(state: seed)
        for _ in 0..<60 {
            let t = Typist()
            let keys = Self.text(&random, parts: 4)
            type(keys, into: t)
            t.type("<left><right>")
            let text = t.marked
            var cursors: [Int] = [t.reply.marked.cursor]
            while t.reply.marked.cursor > 0 {
                t.type("<left>")
                #expect(t.marked == text, "\(keys)")
                #expect(t.reply.marked.cursor < cursors.last!, "\(keys)")
                cursors.append(t.reply.marked.cursor)
                if t.reply.marked.cursor >= cursors[cursors.count - 2] { break }
            }
            #expect(cursors.count == text.count + 1, "\(keys): \(text)")
            for cursor in cursors.reversed().dropFirst() {
                t.type("<right>")
                #expect(t.marked == text && t.reply.marked.cursor == cursor, "\(keys)")
            }
            t.type("<home><end>")
            #expect(t.marked == text, "\(keys)")
        }
    }

    /// And after that it is converted, written with a function key and committed as it is shown,
    /// wherever the cursor is.
    @Test(arguments: seeds(from: 41))
    func whatIsShownIsWhatIsConverted(seed: UInt64) {
        var random = Seeded(state: seed)
        for _ in 0..<60 {
            let keys = Self.text(&random, parts: 3)
            let moves = String(repeating: "<left>", count: Int.random(in: 1..<9, using: &random))
            let t = Typist()
            type(keys, into: t)
            t.type(moves)
            let text = t.marked
            for end in ["<enter>", "<space><enter>", "<f6><esc><enter>", "<space><space><esc><enter>", "<end><enter>"] {
                let u = Typist()
                type(keys, into: u)
                u.type(moves + end)
                let what = "\(keys)\(moves)\(end): \(text)"
                if end != "<space><enter>" { #expect(u.committed == text, "\(what)") }
                let read = Record.read(u.rows).flatMap(\.segments).map(\.reading).joined()
                // What could be a password leaves no record.
                let isKept = Discretion.judge(Array(u.committed.utf8)) == .plain
                #expect(read == (isKept ? Self.plain(text) : ""), "\(what)")
            }
        }
    }

    /// In a text without words, kana can be typed anywhere. Nothing changes behind them, and in front
    /// of them only what makes a word with them.
    @Test(arguments: seeds(from: 61))
    func kanaBetweenKana(seed: UInt64) {
        var random = Seeded(state: seed)
        var same = 0
        var total = 0
        for _ in 0..<100 {
            let t = Typist()
            let keys = (0..<5).map { _ in Self.kana.randomElement(using: &random)! }.joined()
            type(keys, into: t)
            t.type(String(repeating: "<left>", count: Int.random(in: 0..<8, using: &random)))
            if Bool.random(using: &random) { t.type("<end>") }
            // Letters wait to become kana.
            let text = t.marked
            let cursor = String.Index(utf16Offset: t.reply.marked.cursor, in: text)
            guard let last = text[..<cursor].last, !("a"..."z").contains(last), !("ａ"..."ｚ").contains(last) else { continue }
            type("sya", into: t)
            // A mark beside a digit is half width.
            let isInNumber = last.isNumber || text[cursor...].first?.isNumber ?? false
            let look = isInNumber ? Self.plain : { $0 }
            #expect(look(t.marked).hasSuffix(look(String(text[cursor...]))), "\(keys): \(text)")
            total += 1
            if look(t.marked) == look(text[..<cursor] + "しゃ" + text[cursor...]) { same += 1 }
        }
        #expect(total > 50 && Double(same) >= 0.95 * Double(total), "\(same) of \(total)")
    }

    /// Enter commits what is shown. Only keys that wait for more look different: they are full width. And
    /// a word that is in letters only in part becomes whole.
    @Test(arguments: seeds(from: 51))
    func whatIsShownIsWhatIsCommitted(seed: UInt64) {
        var random = Seeded(state: seed)
        for _ in 0..<8 {
            let keys = Array(Self.text(&random, parts: 3).utf8)
            let t = Typist()
            for i in keys.indices {
                t.press(KeyPress(.character(keys[i])))
                let u = Typist()
                for key in keys[...i] { u.press(KeyPress(.character(key))) }
                #expect(u.marked == t.marked && u.committed.isEmpty)
                u.type("<enter>")
                let text = Self.settled(t.marked)
                #expect(
                    u.committed == text || Self.isCompleted(text, u.committed),
                    "\(String(decoding: keys[...i], as: UTF8.self)): \(text), \(u.committed)")
            }
        }
    }

    /// Whether the second text differs only by one word, which is in kana and letters in the first.
    static func isCompleted(_ text: String, _ committed: String) -> Bool {
        let front = zip(text, committed).prefix { $0 == $1 }.count
        let back = zip(text.dropFirst(front).reversed(), committed.dropFirst(front).reversed()).prefix { $0 == $1 }.count
        let old = text.dropFirst(front).dropLast(back)
        let new = committed.dropFirst(front).dropLast(back)
        func isLetter(_ c: Character?) -> Bool { c.map { $0.isASCII && $0.isLetter } ?? false }
        let touchesLetters = old.contains { isLetter($0) } || isLetter(text.dropFirst(front + old.count).first)
            || isLetter(text.prefix(front).last)
        return !new.isEmpty && new.allSatisfy { $0.isASCII } && touchesLetters
    }

    /// What is shown, with the keys that wait at its end as they are when nothing follows.
    static func settled(_ text: String) -> String {
        // The keys t' wait for the i of てぃ.
        let mark = text.hasSuffix("ｔ’") || text.hasSuffix("ｄ’") ? "'" : ""
        let waiting = text.dropLast(mark.count).reversed().prefix { ("ａ"..."ｚ").contains($0) }
        if waiting.isEmpty { return text }
        let front = text.dropLast(waiting.count + mark.count)
        let keys = plain(String(waiting.reversed())) + mark
        return front + (["n": "ん", "ny": "んy"][keys] ?? keys)
    }

    /// One key takes away one character, from either side, until nothing is left.
    @Test(arguments: seeds(from: 11))
    func deletingTakesOneAtATime(seed: UInt64) {
        var random = Seeded(state: seed)
        for _ in 0..<60 {
            let t = Typist()
            let keys = Self.text(&random, parts: 3)
            type(keys, into: t)
            for _ in 0..<Int.random(in: 0..<8, using: &random) { t.type("<left>") }
            while !t.marked.isEmpty {
                let text = t.marked
                let cursor = t.reply.marked.cursor
                if cursor > 0 && (cursor == text.utf16.count || Bool.random(using: &random)) {
                    t.type("<bs>")
                    #expect(t.reply.marked.cursor == cursor - 1, "\(keys): \(text) to \(t.marked)")
                } else {
                    t.type("<del>")
                }
                #expect(t.marked.count == text.count - 1, "\(keys): \(text) to \(t.marked)")
                if t.marked.count >= text.count { break }
            }
            #expect(t.reply.panel.isHidden && t.committed.isEmpty)
        }
    }

    /// What is typed in the middle leaves the text behind it as it was. What is in front of it hardly
    /// ever changes either, unless it is typed into a word.
    @Test(arguments: seeds(from: 21))
    func typingInTheMiddle(seed: UInt64) {
        var random = Seeded(state: seed)
        var same = 0
        var total = 0
        for _ in 0..<60 {
            let t = Typist()
            let keys = Self.text(&random, parts: 3)
            type(keys, into: t)
            for _ in 0..<Int.random(in: 1..<10, using: &random) { t.type("<left>") }
            func sides() -> (front: String, back: String) {
                let units = Array(t.marked.utf16)
                let cursor = t.reply.marked.cursor
                return (String(decoding: units[..<cursor], as: UTF16.self), String(decoding: units[cursor...], as: UTF16.self))
            }
            let before = sides()
            let more = ["ka", "wo", "sya", "nn", "nihongo", "1", "?"].randomElement(using: &random)!
            type(more, into: t)
            let after = sides()
            let what = "\(keys), \(more) behind \(before.front): \(after.front)|\(after.back)"
            // With a digit in front of it, the 。 of 。1 is the point of a number.
            func look(_ text: String) -> String { Self.plain(text).replacing("。", with: ".").replacing("、", with: ",") }
            #expect(look(after.back) == look(before.back), "\(what)")
            // A word can have marks, as re:Invent does.
            let isInWord = before.front.last?.isASCII ?? false && before.back.first.map { $0.isASCII && $0.isLetter } ?? false
            if !isInWord {
                // A word in letters can turn into kana, which are fewer.
                let changed = before.front.dropFirst(zip(before.front, after.front).prefix { $0 == $1 }.count)
                #expect(after.front.count > before.front.count || changed.contains { $0.isASCII && $0.isLetter }, "\(what)")
                total += 1
                if Self.plain(after.front).hasPrefix(Self.plain(before.front)) { same += 1 }
            }
            // Kana between kana and a mark, or before other kana, do not even change its width.
            if more.allSatisfy(\.isLetter), before.front.last.map({ !$0.isASCII }) ?? false {
                #expect(after.back == before.back, "\(what)")
            }
            for _ in 0..<after.front.count { t.type("<bs>") }
            #expect(look(t.marked) == look(after.back) && t.reply.marked.cursor == 0, "\(what)")
        }
        #expect(Double(same) >= 0.85 * Double(total), "\(same) of \(total)")
    }

    /// A conversion that is given up has changed nothing, not even the cursor and the keys that wait there.
    @Test(arguments: seeds(from: 31, 4))
    func convertingAndGoingBack(seed: UInt64) {
        var random = Seeded(state: seed)
        for _ in 0..<60 {
            let (t, other) = (Typist(), Typist())
            let keys = Self.text(&random, parts: 3) + ["", "", "k", "sh", "n", "t"].randomElement(using: &random)!
            let steps = Int.random(in: 0..<4, using: &random)
            let waiting = ["", "", "b", "n", "ky"].randomElement(using: &random)!
            for each in [t, other] {
                type(keys, into: each)
                for _ in 0..<steps { each.type("<left>") }
                if steps > 0 { each.type(waiting) }
            }
            t.type("<space>")
            #expect(!t.segments.isEmpty && t.segments.allSatisfy { !$0.isEmpty }, "\(keys)")
            t.type("<space><down><right><S-left><f7><f10><esc>")
            #expect(!t.marked.isEmpty && t.reply.marked == other.reply.marked, "\(keys)")
            let more = ["", "a", "i", "wo", "tte"].randomElement(using: &random)!
            for each in [t, other] { each.type(more + "<enter>") }
            #expect(t.committed == other.committed, "\(keys), then \(more)")
        }
    }
}

extension Panel {
    var isHidden: Bool { if case .hidden = self { true } else { false } }
}
