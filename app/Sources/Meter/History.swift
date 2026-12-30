import CryptoKit
import Foundation
import SururiEngine
import SururiStore

let firstTime: UInt32 = 1_700_000_000

/// Keys that follow from their ids, so that another process can read the same files. For made-up
/// histories only.
struct DerivedKeys: KeyKeeper {
    let directory: URL

    private func key(_ id: [UInt8]) -> DataKey {
        DataKey(id: id, key: SymmetricKey(data: SHA256.hash(data: Data("meter".utf8) + Data(id))))
    }

    func ids() throws -> [[UInt8]] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).compactMap { name in
            guard name.utf8.count == DataKey.idLength * 2 else { return nil }
            let digits = Array(name)
            let id = stride(from: 0, to: digits.count, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
            return id.count == DataKey.idLength ? id : nil
        }
    }

    func keys() throws -> [DataKey] { try ids().map(key) }
    func create() throws -> DataKey { key(DataKey.random().id) }
    func remove(_ id: [UInt8]) throws {}
}

struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Makes up words, and records of one to three phrases with them.
struct Author {
    private var random = Seeded(11)
    private var words: [(reading: [UInt8], text: [UInt8])] = []
    private var made: [[(word: Int, particle: Int)]] = []
    private let particles = ["", "の", "は", "を", "に", "が", "です", "ます"].map { (Kana.encode($0) ?? [], Array($0.utf8)) }

    init() {
        let kana = Array("あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわん")
        let kanji = Array("会議資料天気散歩料理予定確認連絡対応作業開発設計試験公開更新追加削除修正報告相談共有参加準備開始終了今日明日週月年人間時分前後上下中外大小高低新古長短")
        func some(_ characters: [Character], _ length: ClosedRange<Int>) -> String {
            String((0..<Int.random(in: length, using: &random)).map { _ in characters[Int.random(in: 0..<characters.count, using: &random)] })
        }
        for _ in 0..<30_000 {
            words.append((Kana.encode(some(kana, 2...5)) ?? [], Array(some(kanji, 1...3).utf8)))
        }
    }

    /// A record. Every second one repeats an earlier one.
    mutating func record(_ time: UInt32) -> [UInt8] {
        let phrases: [(word: Int, particle: Int)]
        if made.count > 100, Bool.random(using: &random) {
            phrases = made[Int.random(in: 0..<made.count, using: &random)]
        } else {
            phrases = (0..<Int.random(in: 1...3, using: &random)).map { _ in
                // The first words come far more often.
                let u = Double.random(in: 0..<1, using: &random)
                return (Int(u * u * u * Double(words.count)), Int.random(in: 0..<particles.count, using: &random))
            }
            made.append(phrases)
        }
        return Self.row(phrases.map { phrase in
            let (reading, text) = words[phrase.word]
            let (tail, tailText) = particles[phrase.particle]
            return (reading + tail, reading.count, text + tailText, text.count)
        }, time)
    }

    /// A record in the form that `hist.record` in the engine describes.
    static func row(_ phrases: [(reading: [UInt8], head: Int, text: [UInt8], textHead: Int)], _ time: UInt32) -> [UInt8] {
        var row: [UInt8] = []
        row.appendU16(8 + phrases.reduce(0) { $0 + 6 + $1.reading.count + $1.text.count })
        row += [0, UInt8(phrases.count)]
        row.appendU32(time)
        for phrase in phrases {
            row += [UInt8(phrase.reading.count), UInt8(phrase.head)]
            row.appendU16(phrase.text.count)
            row.appendU16(phrase.textHead)
        }
        for phrase in phrases { row += phrase.reading }
        for phrase in phrases { row += phrase.text }
        return row
    }
}

struct NotAHistory: Error {}

/// Only a new folder or one with a history. The store removes everything there that has the name of an old one.
func openStore(_ folder: URL, now: UInt32) throws -> HistoryStore {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    guard names.isEmpty || names.contains("current") else { throw NotAHistory() }
    return HistoryStore(directory: folder, keys: DerivedKeys(directory: folder), seed: [], now: { now })
}

func makeHistory(_ folder: URL, _ records: Int) async throws {
    let store = try openStore(folder, now: firstTime + UInt32(records) * 10)
    var author = Author()
    // In portions, so that the compression dictionary is chosen from the history on the way.
    var rows: [UInt8] = []
    for i in 0..<records {
        rows += author.record(firstTime + UInt32(i) * 10)
        if i + 1 == records || i + 1 == 5000 || i % 50_000 == 49_999 {
            store.add(rows)
            rows = []
            await store.flush()
        }
    }
    say("%d records in %.1f MB", store.count, Double(store.size) / 1e6)
}

func measureStore(_ folder: URL) async throws {
    let dictionary = try openDictionary()
    let clock = ContinuousClock()
    let before = footprint()
    let time = UInt32(Date().timeIntervalSince1970)
    let store = try openStore(folder, now: time)
    let start = await clock.measure {
        store.start()
        await store.flush()
    }
    guard store.state == .ready, store.damaged == 0, store.count > 0 else { throw Unmeasured(description: "there is no good history") }
    say("%d records, %.1f bytes each on disk", store.count, Double(store.size) / Double(store.count))
    say("loaded in %.0f ms", start.milliseconds)
    try await Task.sleep(for: .seconds(1))
    say("memory: %.1f MB before, %.1f MB after, of which the index %.1f MB", before, footprint(), Double(store.past.main.size) / 1e6)

    var author = Author()
    var adds: [Double] = []
    for i in 0..<300 {
        let row = author.record(time + UInt32(i))
        adds.append(clock.measure { store.add(row) }.milliseconds)
        await store.flush()
    }
    print("adding a record: \(spread(adds))")
    say("memory: %.1f MB", footprint())

    let rare = "稀有語甲"
    let reading = Kana.encode("ぴよぴよ") ?? []
    store.add(Author.row([(reading, reading.count, Array(rare.utf8), rare.utf8.count)], firstTime + 5))
    await store.flush()
    for (name, term) in [
        ("common", "会"), ("common in romaji", "ka"), ("rare", rare), ("absent", "存在しない語句"),
        ("absent in romaji", "pyopyopyo"),
    ] {
        let query = SearchQuery(term, dictionary: dictionary)
        var times: [Double] = []
        var found = 0
        for _ in 0..<100 {
            let began = clock.now
            found = try await store.search(query, limit: 200).sentences.count
            times.append((clock.now - began).milliseconds)
        }
        print("search, \(name): \(spread(times)), \(found) found")
    }
    say("memory: %.1f MB after searching", footprint())
    if let sentence = try await store.search(SearchQuery(rare, dictionary: dictionary), limit: 1).sentences.first {
        let began = clock.now
        try await store.delete(sentence)
        say("deleting one: %.0f ms, %.1f bytes each on disk then", (clock.now - began).milliseconds, Double(store.size) / Double(store.count))
    }
    try await Task.sleep(for: .seconds(1))
    say("memory: %.1f MB in the end", footprint())
    try await waitIfAsked()
}
