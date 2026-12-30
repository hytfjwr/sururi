import Foundation
import CSururi
import Synchronization
import Testing
@testable import SururiEngine

/// The dictionary that tools/build-dictionary.sh makes.
let dictionary = try! DictionaryFile(
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../build/sururi.dic").standardizedFileURL)

@Suite struct EngineTests {
    let now: UInt32 = 1_800_000_000

    /// A record of one phrase.
    func record(_ reading: String, _ text: String, at time: UInt32) -> [UInt8] {
        let key = Kana.encode(reading)!
        var r: [UInt8] = []
        r.appendU16(14 + key.count + text.utf8.count)
        r += [0, 1]
        r.appendU32(time)
        r += [UInt8(key.count), UInt8(key.count)]
        r.appendU16(text.utf8.count)
        r.appendU16(text.utf8.count)
        return r + key + Array(text.utf8)
    }

    @Test func conversion() throws {
        let phrases = try dictionary.convert(Kana.encode("わたしのなまえはなかのです")!, now: now)
        #expect(phrases.map { $0.candidates[0].string } == ["私の", "名前は", "中野です"])
        #expect(phrases.map(\.start) == [0, 4, 8] && phrases.map(\.length) == [4, 4, 5])
        let set = try dictionary.convert(Kana.encode("きょうはいいてんき")!, fixed: [6], now: now)
        #expect(set[0].length == 6 && set[0].candidates[0].string == "今日はいい")
        #expect(throws: EngineError.malformed) { try dictionary.convert(Kana.encode("きょう")!, fixed: [9], now: now) }
        #expect(try dictionary.convert([], now: now).isEmpty)
    }

    @Test func suggestions() throws {
        let typed = Array("arigatpu".utf8)
        let split = try split("arigatpu", [.english])
        let reading = split.units.flatMap(\.codes)
        let spans = split.units.flatMap { unit in unit.codes.indices.map { UInt8($0 == 0 ? unit.keys : 0) } }
        let list = try dictionary.predict(reading, state: split.state, typed: typed, spans: spans, now: now)
        #expect(list.contains { $0.string == "ありがとう" && $0.isCorrection })
    }

    func split(_ keys: String, _ options: Split.Options, cursor: Int? = nil) throws -> Split {
        let keys = Array(keys.utf8)
        return try dictionary.split(
            keys, uses: keys.map { _ in .open }, cursor: cursor ?? keys.count, options: options, now: now)
    }

    /// The units with English words in brackets.
    func show(_ split: Split) -> String {
        split.units.map { ($0.isFirst ? "[" : "") + Kana.hiragana($0.codes) + ($0.isWaiting ? "~" : "") }.joined()
    }

    @Test func englishWords() throws {
        #expect(show(try split("konoapurike-syonharustdekaite", [.english])) == "このあぷりけーしょんは[Rustでかいて")
        #expect(show(try split("rustk", [.english])) == "[Rustk~")
        #expect(show(try split("rustk", [.english, .ended])) == "[rust[k")
        #expect(show(try split("kyo", [.english], cursor: 2)) == "ky~お")
        #expect(show(try split("demo", [.english])) == "でも")
        #expect(show(try split("demo", [.english, .ended, .other])) == "[demo")
        #expect(try split("kyouha", [.english, .ended, .other]).units.isEmpty)
        #expect(try split("", [.english]).units.isEmpty)
        #expect(throws: EngineError.malformed) { try split("a b", [.english]) }
        let long = String(repeating: "ka", count: DictionaryFile.maxKeys / 2)
        #expect(try split(long, [.english]).units.count == DictionaryFile.maxKeys / 2)
        #expect(throws: EngineError.malformed) { try split(long + "a", [.english]) }
    }

    @Test func pastComesFirst() throws {
        let index = try HistoryIndex.empty.adding(record("はし", "箸", at: now - 100))
        let past = Past(main: .empty, recent: index)
        let first = try dictionary.convert(Kana.encode("はし")!, past: past, now: now)[0].candidates[0]
        #expect(first.string == "箸" && first.isUsed)
        #expect(throws: EngineError.malformed) { try index.adding([1, 2, 3]) }
    }

    /// What the person has registered stays, and so does what everybody has.
    @Test func someOfThePastIsLeftOut() throws {
        let index = try HistoryIndex.empty.adding(record("かいぎしつ", "会議室", at: now - 100)).adding(record("かいぎ", "会議4649", at: now - 90))
        let table = try UserTable([UserWord(reading: "かいぎ", text: "懐疑4649", kind: .word, time: 1)])
        let past = Past(main: .empty, recent: index, user: table)
        var list = try dictionary.predict(Kana.encode("かいぎ")!, state: 0, typed: Array("kaigi".utf8), spans: [2, 1, 2], past: past, now: now)
        let all = list.map(\.string)
        #expect(["会議室", "会議4649", "懐疑4649"].allSatisfy(all.contains))
        list.removeUsed { $0.contains(UInt8(ascii: "4")) }
        #expect(list.map(\.string) == all.filter { $0 != "会議4649" } && list.count == all.count - 1)
        list.removeUsed { _ in true }
        #expect(list.contains { $0.string == "懐疑4649" } && !list.contains { $0.string == "会議室" })
    }

    @Test func romaji() {
        let k = dictionary.step(0, UInt8(ascii: "k"))
        #expect(k.codes.isEmpty && dictionary.pending(k.state) == Array("k".utf8))
        #expect(dictionary.step(k.state, UInt8(ascii: "a")) == .init(state: 0, codes: Kana.encode("か")!))
        let n = dictionary.step(0, UInt8(ascii: "n"))
        #expect(dictionary.flush(n.state) == Kana.encode("ん")!)
        #expect(dictionary.spelling(Kana.code("し")!) == Array("si".utf8))
        #expect(dictionary.step(0, UInt8(ascii: "1")).codes == Array("1".utf8))
    }

    /// What is left when a part of a kana is deleted has to be spelled anew.
    @Test func everyKanaThatKeysMakeCanBeSpelled() {
        var seen: Set<UInt8> = [0]
        var left: [UInt8] = [0]
        while let state = left.popLast() {
            var made = dictionary.flush(state)
            for key in UInt8(0x20)...0x7E {
                let step = dictionary.step(state, key)
                made += step.codes
                if seen.insert(step.state).inserted { left.append(step.state) }
            }
            #expect(made.allSatisfy { !dictionary.spelling($0).isEmpty })
        }
        #expect(seen.count > 50)
    }

    @Test func kana() {
        #expect(Kana.encode("ゔぁー、。「」") != nil && Kana.encode("漢") == nil)
        #expect(Kana.hiragana(Kana.encode("らーめん")!) == "らーめん")
        #expect(Kana.katakana(Kana.encode("らーめん1!")!) == "ラーメン1!")
    }

    @Test func blocks() throws {
        var rows: [UInt8] = []
        for i in 0..<300 { rows += record("かいぎ", "会議", at: now + UInt32(i * 1000)) + record("しりょう", "資料", at: now + UInt32(i * 1000 + 500)) }
        #expect(try HistoryRows.count(rows) == 600)
        let words = try HistoryRows.chooseDictionary(rows, limit: 4096)
        let block = try HistoryRows.pack(rows, dictionary: words)
        #expect(block.count < rows.count / 4)
        #expect(try HistoryRows.unpack(block, dictionary: words) == rows)
        // Term 0, in the readings, かい.
        let found = try HistoryRows.find([0, 0, 2] + Kana.encode("かい")!, block: block, dictionary: words, limit: 5)
        #expect(found.u32(12) == 6 && String(decoding: found[20..<26], as: UTF8.self) == "会議")
        #expect(found.u32(16) == 1 && found.u32(26) == 0 && found.u32(30) == 6)
        #expect(try HistoryRows.find([0, 0, 1] + Kana.encode("ぬ")!, block: block, dictionary: words, limit: 5).isEmpty)
        #expect(throws: EngineError.malformed) { try HistoryRows.count([1]) }
    }

    @Test func aDamagedFileIsRefused() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data([1, 2, 3]).write(to: url)
        #expect(throws: DictionaryFile.Failure.damaged) { try DictionaryFile(url) }
        #expect(throws: DictionaryFile.Failure.unreadable) { try DictionaryFile(url.appending(path: "x")) }
    }

    /// If it gave its memory back twice, the second time could take what another thread has just got.
    @Test func aDamagedFileGivesItsMemoryBackOnce() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data([1, 2, 3]).write(to: url)
        let lost = Atomic(0), page = Int(getpagesize())
        DispatchQueue.concurrentPerform(iterations: 8) { worker in
            for _ in 0..<1000 {
                guard worker % 2 == 0 else {
                    _ = try? DictionaryFile(url)
                    continue
                }
                let mine = mmap(nil, page, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0)
                // This fails if the page is not there any more.
                if msync(mine, page, MS_ASYNC) == 0 { munmap(mine, page) } else { lost.add(1, ordering: .relaxed) }
            }
        }
        #expect(lost.load(ordering: .relaxed) == 0)
    }

    /// A trap must not be taken for "nothing found", and must not stay behind for the next call.
    @Test func anErrorInsideTheEngineIsReported() throws {
        // An index with a good size but nothing sensible in it.
        let broken = Past(main: try .copying([UInt8](repeating: 0xFF, count: 4096)), recent: .empty)
        #expect(throws: EngineError.self) { try dictionary.convert(Kana.encode("はし")!, past: broken, now: now) }
        #expect(sururi_last_trap_code() != 0)
        #expect(try dictionary.convert(Kana.encode("はし")!, now: now)[0].candidates.count > 3)
        let rows = record("かいぎ", "会議", at: now)
        #expect(try HistoryRows.find([0, 0, 1] + Kana.encode("ぬ")!, rows: rows, limit: 5).isEmpty)
    }
}
