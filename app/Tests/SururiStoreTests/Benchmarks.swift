import CryptoKit
import Darwin
import Foundation
import Testing
@testable import SururiStore

/// Measurements on made-up histories. Run in release with `SURURI_BENCH` set, to a number of
/// records to measure only that one. With `SURURI_BENCH_DIR`, the histories stay there, so that a
/// second run measures in a process that did not make them. The footprint depends much on whether
/// the process was started with `MallocLargeCache=0`.
@Suite(.serialized) struct Benchmarks {
    private static let environment = ProcessInfo.processInfo.environment

    private static let sizes = environment["SURURI_BENCH"].flatMap(Int.init).flatMap { $0 > 1 ? [$0] : nil }
        ?? [100_000, 1_000_000]

    /// Keys follow from their ids, so that another process can read the same files. For made-up
    /// data only.
    private struct DerivedKeys: KeyKeeper {
        let directory: URL

        private func key(_ id: [UInt8]) -> DataKey {
            DataKey(id: id, key: SymmetricKey(data: SHA256.hash(data: Data("bench".utf8) + Data(id))))
        }
        func ids() throws -> [[UInt8]] {
            ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).compactMap { Hex.id($0) }
        }
        func keys() throws -> [DataKey] { try ids().map(key) }
        func create() throws -> DataKey { key(DataKey.random().id) }
        func remove(_ id: [UInt8]) throws {}
    }

    /// Made-up words and phrases.
    private struct Writer {
        var random = Seeded(11)
        private var words: [(reading: [UInt8], text: [UInt8])] = []
        private var made: [[(Int, Int)]] = []
        private let particles = ["", "の", "は", "を", "に", "が", "です", "ます"]
        private let kana = Array("あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわん")
        private let kanji = Array("会議資料天気散歩料理予定確認連絡対応作業開発設計試験公開更新追加削除修正報告相談共有参加準備開始終了今日明日週月年人間時分前後上下中外大小高低新古長短")

        init() {
            for _ in 0..<30_000 {
                let reading = String((0..<Int.random(in: 2...5, using: &random)).map { _ in kana.randomElement(using: &random)! })
                let text = String((0..<Int.random(in: 1...3, using: &random)).map { _ in kanji.randomElement(using: &random)! })
                words.append((Kana.encode(reading)!, Array(text.utf8)))
            }
        }

        /// Appends a record of 1 to 3 phrases; every second one repeats an earlier one.
        mutating func record(time: UInt32, into rows: inout [UInt8]) {
            let phrases: [(Int, Int)]
            if made.count > 100, Bool.random(using: &random) {
                phrases = made[Int.random(in: 0..<made.count, using: &random)]
            } else {
                phrases = (0..<Int.random(in: 1...3, using: &random)).map { _ in
                    // Low numbers come far more often.
                    let u = Double.random(in: 0..<1, using: &random)
                    return (Int(u * u * u * Double(words.count)), Int.random(in: 0..<particles.count, using: &random))
                }
                made.append(phrases)
            }
            var segments: [UInt8] = []
            var readings: [UInt8] = []
            var surfaces: [UInt8] = []
            for (word, particle) in phrases {
                let tail = Kana.encode(particles[particle])!
                let (reading, text) = words[word]
                let surface = text + Array(particles[particle].utf8)
                segments += [UInt8(reading.count + tail.count), UInt8(reading.count)]
                segments.appendU16(surface.count)
                segments.appendU16(text.count)
                readings += reading + tail
                surfaces += surface
            }
            rows.appendU16(8 + segments.count + readings.count + surfaces.count)
            rows += [0, UInt8(phrases.count)]
            rows.appendU32(time)
            rows += segments + readings + surfaces
        }
    }

    private static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1e6 : 0
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
    }

    private static func spread(_ times: [Double]) -> String {
        let sorted = times.sorted()
        return String(format: "median %.3f ms, 99%% %.3f ms", sorted[sorted.count / 2], sorted[(sorted.count * 99) / 100])
    }

    @Test(.enabled(if: environment["SURURI_BENCH"] != nil), arguments: sizes)
    func measure(_ records: Int) async throws {
        let kept = Self.environment["SURURI_BENCH_DIR"]
        let root = URL(filePath: kept ?? NSTemporaryDirectory() + "sururi-bench-\(UUID().uuidString)")
        let directory = root.appending(path: "\(records)", directoryHint: .isDirectory)
        defer { if kept == nil { try? FileManager.default.removeItem(at: root) } }
        let keys = DerivedKeys(directory: directory)
        let now = baseTime + UInt32(records) * 10
        func open() -> HistoryStore {
            HistoryStore(directory: directory, keys: keys, seed: seed, now: { now })
        }
        var writer = Writer()
        let clock = ContinuousClock()
        func say(_ line: String) { print("BENCH \(records): \(line)") }

        var rows: [UInt8] = []
        if !FileManager.default.fileExists(atPath: directory.appending(path: "current").path) {
            let store = open()
            store.start()
            // In portions, so that the dictionary is chosen from the history on the way.
            var i = 0
            for end in [5000, 50_000, records] {
                while i < end {
                    writer.record(time: baseTime + UInt32(i) * 10, into: &rows)
                    i += 1
                }
                store.add(rows)
                rows = []
                await store.flush()
            }
            say(String(format: "prepared %d records", store.count))
            if kept != nil { return }
        }
        // Words that the measurements look for, the same in every run.
        var probe = Writer()
        for i in 0..<300 { probe.record(time: baseTime + UInt32(i), into: &rows) }
        let sample = Rows.records(rows)

        malloc_zone_pressure_relief(nil, 0)
        let before = Self.footprint()
        let store = open()
        let start = await clock.measure {
            store.start()
            await store.flush()
        }
        #expect(store.state == .ready && store.damaged == 0 && store.count >= records)
        say(String(format: "size on disk %.1f MB (%.1f bytes a record)", Double(store.size) / 1e6, Double(store.size) / Double(store.count)))
        say(String(format: "start until ready %.0f ms", Self.milliseconds(start)))
        try await Task.sleep(for: .seconds(2))
        say(String(format: "large index %.1f MB", Double(store.past.main.bytes.count) / 1e6))
        say(String(format: "footprint %.1f MB before the store, %.1f MB after loading", before, Self.footprint()))

        var adds: [Double] = []
        for record in sample {
            let one = Array(rows[record.range])
            adds.append(Self.milliseconds(clock.measure { store.add(one) }))
            await store.flush()
        }
        say("add: \(Self.spread(adds)), max \(String(format: "%.3f", adds.max() ?? 0)) ms")

        // Words that only occur in one record, to search for and to delete.
        var special: [UInt8] = []
        let rare = Entry(reading: "ぴよぴよ", text: "稀有語甲", time: now - 1_000_000)
        special = rare.row
        store.add(special)
        await store.flush()
        for (name, term, limit) in [
            ("common (limit 200)", "会", 200), ("common reading (limit 200)", "ka", 200), ("rare", rare.text, 200),
            ("absent", "存在しない語句", 200), ("absent romaji", "pyopyopyo", 200),
        ] {
            let query = SearchQuery(term, dictionary: dictionary)
            var times: [Double] = []
            var found = 0
            for _ in 0..<50 {
                let began = clock.now
                found = try await store.search(query, limit: limit).sentences.count
                times.append(Self.milliseconds(clock.now - began))
            }
            say("search \(name): \(Self.spread(times)), \(found) found")
        }

        let target = try #require(try await find(rare.text, in: store).first)
        let began = clock.now
        try await store.delete(target)
        say(String(format: "one delete %.0f ms", Self.milliseconds(clock.now - began)))
        #expect(try await find(rare.text, in: store).isEmpty)
        try await Task.sleep(for: .seconds(3))
        say(String(format: "footprint idle afterwards %.1f MB", Self.footprint()))
    }
}
