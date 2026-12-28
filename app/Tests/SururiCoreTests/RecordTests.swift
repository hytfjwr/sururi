import SururiCore
import Testing

/// One record as the engine's `hist.record` describes it.
struct Record {
    var flags: UInt8
    var segments: [(reading: String, text: String, head: String, readingHead: String)] = []

    static func read(_ rows: [UInt8]) -> [Record] {
        var out: [Record] = []
        var at = 0
        while at < rows.count {
            let count = Int(rows[at + 3])
            var record = Record(flags: rows[at + 2])
            var reading = at + 8 + count * 6
            var text = reading + (0..<count).reduce(0) { $0 + Int(rows[at + 8 + $1 * 6]) }
            for i in 0..<count {
                let p = at + 8 + i * 6
                let (r, rh, t, th) = (Int(rows[p]), Int(rows[p + 1]), rows.u16(p + 2), rows.u16(p + 4))
                record.segments.append((
                    Kana.hiragana(rows[reading..<reading + r]),
                    String(decoding: rows[text..<text + t], as: UTF8.self),
                    String(decoding: rows[text..<text + th], as: UTF8.self),
                    Kana.hiragana(rows[reading..<reading + rh])))
                reading += r
                text += t
            }
            out.append(record)
            at += rows.u16(at)
        }
        return out
    }
}

@Suite struct RecordTests {
    let continues: UInt8 = 1
    let direct: UInt8 = 2

    /// The flags of the records of typing.
    func flags(_ t: Typist) -> [UInt8] { Record.read(t.rows).map(\.flags) }

    @Test func aDirectCommit() {
        let t = Typist()
        t.type("ka<enter>")
        let records = Record.read(t.rows)
        #expect(records.count == 1 && records[0].flags == direct && records[0].segments.count == 1)
        #expect(records[0].segments[0].reading == "か" && records[0].segments[0].text == "か")
        #expect(records[0].segments[0].head == "か")
    }

    @Test func aConversionKeepsItsPhrases() {
        let t = Typist()
        t.type("watasinonamae<space><enter>")
        let records = Record.read(t.rows)
        #expect(records.map(\.flags) == [0])
        #expect(records[0].segments.map(\.text) == ["私の", "名前"])
        #expect(records[0].segments.map(\.reading) == ["わたしの", "なまえ"])
        #expect(records[0].segments[0].head == "私" && records[0].segments[0].readingHead == "わたし")
    }

    @Test func aFormHasNoParticles() {
        let t = Typist()
        t.type("watasino<f7><enter>")
        #expect(Record.read(t.rows)[0].segments[0].head == "ワタシノ")
    }

    @Test func theNextCommitGoesOn() {
        let t = Typist()
        t.type("ka<enter>")
        t.clock.time += 60
        t.type("ki<enter>")
        t.clock.time += 61
        t.type("ku<enter>")
        #expect(flags(t) == [direct, direct | continues, direct])
    }

    @Test(arguments: [".", "!", "?"])
    func notAfterTheEndOfASentence(mark: String) {
        let t = Typist()
        t.type("ka\(mark)<enter>ki<enter>")
        #expect(flags(t) == [direct, direct])
    }

    @Test func notAfterTheContextBreaks() {
        let t = Typist()
        t.type("ka<enter>")
        t.session.breakContext()
        t.type("ki<enter><left>ku<enter><C-a>ke<enter>")
        #expect(flags(t) == [direct, direct, direct, direct])
        t.type("<space>ko<enter>")
        #expect(flags(t).last == direct | continues)
    }

    @Test func nothingWhenPrivateOrNotRecording() {
        let secret = Typist()
        secret.session.isPrivate = true
        secret.type("ka<enter>ki<space><enter>")
        #expect(secret.rows.isEmpty && !secret.committed.isEmpty)

        let paused = Typist()
        paused.type("ka<enter>")
        paused.session.records = false
        paused.type("ki<enter>")
        #expect(paused.reply.rows.isEmpty)
        paused.session.records = true
        paused.type("ku<enter>")
        #expect(flags(paused) == [direct, direct])
    }

    @Test func aLongReadingIsRecordedInParts() {
        let t = Typist()
        t.type(String(repeating: "a", count: 256) + "<enter>")
        #expect(t.committed == String(repeating: "あ", count: 256))
        let records = Record.read(t.rows)
        #expect(flags(t) == [direct, direct | continues] && records.flatMap(\.segments).map(\.text).joined() == t.committed)
    }

    @Test func manyPhrasesBecomeSeveralRecords() {
        let t = Typist()
        t.type(String(repeating: "kiga", count: 70) + "<space><enter>")
        let records = Record.read(t.rows)
        #expect(records.count == 2 && records[0].segments.count == 64)
        #expect(records[1].flags & continues != 0)
        #expect(records.flatMap(\.segments).map(\.text).joined() == t.committed)
    }

    @Test func aSuggestionIsRecordedAsAConversion() {
        let t = Typist()
        t.type("watasinonamae<tab><enter>")
        let records = Record.read(t.rows)
        #expect(records.count == 1 && records[0].flags == 0)
        #expect(records[0].segments.map(\.text).joined() == t.committed)
    }

    @Test func whatWasChosenComesFirstTheNextTime() throws {
        let t = Typist()
        t.type("hasi<space><space><space>")
        let chosen = t.marked
        t.type("<enter>")
        t.session.past.recent = try HistoryIndex.empty.adding(t.rows)
        t.session.breakContext()
        t.type("hasi<space>")
        #expect(t.marked == chosen)
        t.type("<space>")
        #expect(t.choices[0].isUsed)
    }

    /// A width that was chosen once wins over the setting.
    @Test func whatWasChosenKeepsItsWidth() throws {
        let t = Typist()
        t.type("sugoi!<space><S-right><space>")
        for _ in 1..<t.choices.count { t.type("<space>") }
        #expect(t.marked == "すごい！")
        t.type("<up><enter>")
        #expect(t.committed == "すごい!")
        t.session.past.recent = try HistoryIndex.empty.adding(t.rows)
        t.session.breakContext()
        t.type("sugoi!<space>")
        #expect(t.segments == ["すごい!"])
    }
}
