import Foundation
import SururiCore
@testable import SururiEngine
import Testing

/// SplitMix64, so that a failure can be repeated.
struct Seeded: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The seeds of a random test. With SURURI_SEEDS there are that many, which find what the usual ones miss.
func seeds(from first: UInt64, _ usual: UInt64 = 6) -> [UInt64] {
    let count = ProcessInfo.processInfo.environment["SURURI_SEEDS"].flatMap(UInt64.init)
    return Array(count.map { first * 1000..<first * 1000 + $0 } ?? first..<first + usual)
}

@Suite struct RandomTests {
    @Test(arguments: seeds(from: 1))
    func anyKeys(seed: UInt64) throws {
        var random = Seeded(state: seed)
        let letters = Array("aiueoaiueokstnhmyrwgzdbpnnnxlqjfvc".utf8) + Array("-,.!?()[]/%:~'\"\\ 0123456789AZ<>`".utf8)
        let keys: [KeyPress.Key] = [
            .space, .space, .space, .enter, .tab, .backspace, .backspace, .delete, .escape, .left, .right, .up,
            .down, .home, .end, .pageUp, .pageDown, .function(6), .function(7), .function(8), .function(9),
            .function(10), .eisu, .kana, .other,
        ]
        let addresses = ["https://", "@example.com", "localhost:3000/", "~/", ".pdf", "example.com/"]
        let t = Typist()
        for i in 0..<4000 {
            if i % 200 < 3 { t.type(addresses.randomElement(using: &random)!) }
            var key: KeyPress
            if Int.random(in: 0..<100, using: &random) < 65 {
                key = KeyPress(.character(letters.randomElement(using: &random)!))
            } else {
                key = KeyPress(keys.randomElement(using: &random)!)
            }
            if Int.random(in: 0..<100, using: &random) < 8 { key.shift = true }
            if Int.random(in: 0..<100, using: &random) < 3 { key.control = true }
            let mode = t.session.mode
            let reply = t.press(key)
            if case .character(let c) = key.key, c != 0x20, !key.control, mode == .hiragana {
                #expect(!reply.commit.isEmpty || !t.marked.isEmpty, "seed \(seed), key \(i)")
            }
            if i % 500 == 0 {
                t.take(t.session.select([.hiragana, .katakana].randomElement(using: &random)!))
                t.session.past.recent = try HistoryIndex.empty.adding(t.rows)
            }
            if i % 700 == 0 { t.session.settings.width.digits = .full }
            if i % 900 == 0 { t.session.settings.width.digits = .half }
            if t.session.mode == .roman { t.press(KeyPress(.kana)) }
        }
        try expectTheHistoryHasAll(of: t, seed)
    }

    /// Only the number of spaces in a row is not kept, nor are those between two sentences.
    func expectTheHistoryHasAll(of t: Typist, _ seed: UInt64) throws {
        func words(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        var rest = words(t.written)[...]
        for sentence in try t.sentences() {
            let next = try #require(rest.range(of: words(sentence)), "seed \(seed)")
            #expect(rest[..<next.lowerBound].allSatisfy { $0.isWhitespace }, "seed \(seed)")
            rest = rest[next.upperBound...]
        }
        #expect(rest.allSatisfy { $0.isWhitespace }, "seed \(seed)")
    }

    /// Long compositions, where few keys end them.
    @Test(arguments: seeds(from: 7, 3))
    func longCompositions(seed: UInt64) throws {
        var random = Seeded(state: seed)
        let letters = Array("aiueoksn-.1".utf8)
        let keys: [KeyPress] = Typist.parse("<left><right><bs><del><home><end><space><S-left><S-right><esc><f10><tab>")
        let t = Typist()
        for _ in 0..<3000 {
            if Int.random(in: 0..<100, using: &random) < 85 {
                t.press(KeyPress(.character(letters.randomElement(using: &random)!)))
            } else {
                t.press(keys.randomElement(using: &random)!)
            }
        }
        #expect(t.written.count > 200)
        try expectTheHistoryHasAll(of: t, seed)
    }

    /// The history may be damaged in a way that nobody has thought of. Kana can still be typed.
    @Test func aDamagedHistoryLeavesKana() throws {
        let t = Typist()
        t.session.past.recent = try .copying([UInt8](repeating: 0xFF, count: 4096))
        t.type("kyouha")
        #expect(t.marked == "きょうは")
        t.type("<space>")
        #expect(t.marked == "きょうは")
        t.type("<space>")
        #expect(t.marked == "キョウハ")
        t.type("<enter>rust<enter>")
        #expect(t.committed.hasPrefix("キョウハ") && !t.reply.rows.isEmpty)
    }
}
