import Foundation
import SururiCore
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
            (0xFF01...0xFF5E).contains($0.value) ? UnicodeScalar($0.value - 0xFEE0)! : $0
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
    @Test(arguments: 1...6 as ClosedRange<UInt64>)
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

    /// One key takes away one character, from either side, until nothing is left.
    @Test(arguments: 11...16 as ClosedRange<UInt64>)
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
    @Test(arguments: 21...26 as ClosedRange<UInt64>)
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
            #expect(Self.plain(after.back) == Self.plain(before.back), "\(what)")
            func isLetter(_ c: Character?) -> Bool { c.map { $0.isASCII && $0.isLetter } ?? false }
            if !isLetter(before.front.last) || !isLetter(before.back.first) {
                #expect(after.front.count > before.front.count, "\(what)")
                total += 1
                if Self.plain(after.front).hasPrefix(Self.plain(before.front)) { same += 1 }
            }
            for _ in 0..<after.front.count { t.type("<bs>") }
            #expect(t.marked == after.back && t.reply.marked.cursor == 0, "\(what)")
        }
        #expect(Double(same) >= 0.85 * Double(total), "\(same) of \(total)")
    }

    /// A conversion that is given up shows the text again, and Enter commits what is shown.
    @Test(arguments: 31...34 as ClosedRange<UInt64>)
    func convertingAndGoingBack(seed: UInt64) {
        var random = Seeded(state: seed)
        for _ in 0..<60 {
            let t = Typist()
            let keys = Self.text(&random, parts: 3)
            type(keys, into: t)
            t.type("<space>")
            #expect(!t.segments.isEmpty && t.segments.allSatisfy { !$0.isEmpty }, "\(keys)")
            t.type("<space><down><right><S-left><f7><f10><esc>")
            if t.isListing { t.type("<esc>") }
            let text = t.marked
            #expect(!text.isEmpty, "\(keys)")
            t.type("<enter>")
            #expect(t.committed == text, "\(keys)")
        }
    }
}

extension Panel {
    var isHidden: Bool { if case .hidden = self { true } else { false } }
}
