import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import SururiStore

/// The dictionary that tools/build-dictionary.sh makes.
let dictionary = try! DictionaryFile(
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../build/sururi.dic").standardizedFileURL)

let baseTime: UInt32 = 1_800_000_000

/// Keys that last as long as the test, with switches for what can go wrong.
final class MemoryKeyKeeper: KeyKeeper {
    struct State {
        var keys: [DataKey] = []
        var unreadable: Set<[UInt8]> = []
        var failsCreate = false
        var failsKeys = false
        var failsRemove = false
        var failsIDs = false
        var onCreate: (@Sendable () -> Void)?
    }
    struct Failure: Error {}

    let state = Mutex(State())

    func keys() throws -> [DataKey] {
        try state.withLock {
            if $0.failsKeys { throw Failure() }
            let unreadable = $0.unreadable
            return $0.keys.filter { !unreadable.contains($0.id) }
        }
    }

    func ids() throws -> [[UInt8]] {
        try state.withLock {
            if $0.failsIDs { throw Failure() }
            return $0.keys.map(\.id)
        }
    }

    func create() throws -> DataKey {
        let hook = try state.withLock {
            if $0.failsCreate { throw Failure() }
            return $0.onCreate
        }
        hook?()
        let key = DataKey.random()
        state.withLock { $0.keys.append(key) }
        return key
    }

    func remove(_ id: [UInt8]) throws {
        try state.withLock {
            if $0.failsRemove { throw Failure() }
            $0.keys.removeAll { $0.id == id }
        }
    }

    var all: [DataKey] { state.withLock { $0.keys } }
}

final class Clock: Sendable {
    let time = Mutex(baseTime)
    func set(_ value: UInt32) { time.withLock { $0 = value } }
}

/// A made-up record of one phrase.
struct Entry: Equatable, Sendable {
    var reading: String
    var text: String
    var time: UInt32
    var continues = false

    var row: [UInt8] {
        let codes = Kana.encode(reading) ?? []
        var r: [UInt8] = []
        r.appendU16(14 + codes.count + text.utf8.count)
        r += [continues ? 1 : 0, 1]
        r.appendU32(time)
        r += [UInt8(codes.count), UInt8(codes.count)]
        r.appendU16(text.utf8.count)
        r.appendU16(text.utf8.count)
        return r + codes + Array(text.utf8)
    }
}

let words = [("かいぎ", "会議"), ("しりょう", "資料"), ("てんき", "天気"), ("さんぽ", "散歩"), ("りょうり", "料理")]

/// Record `i`: each has a text of its own. `padding` makes it longer.
func entry(_ i: Int, padding: Int = 0) -> Entry {
    let word = words[i % words.count]
    return Entry(
        reading: word.0, text: "\(word.1)\(i)番" + String(repeating: "。", count: padding), time: baseTime + UInt32(i))
}

func rows(_ entries: [Entry]) -> [UInt8] { entries.flatMap(\.row) }

let seed = Array("かいぎしりょうてんきさんぽりょうり会議資料天気散歩料理番".utf8)

/// Everything that the tests write is in here. It goes when the last of them has ended: what a
/// store has been asked for may be written only after the end of its test.
let temporary: URL = {
    atexit { try? FileManager.default.removeItem(at: temporary) }
    return FileManager.default.temporaryDirectory.appending(path: "sururi-test-\(getpid())", directoryHint: .isDirectory)
}()

/// The stores of a place that have not ended.
final class Running: Sendable {
    private let stores = Mutex<[HistoryStore]>([])

    func start(_ store: HistoryStore) {
        end()
        stores.withLock { $0 = [store] }
    }

    /// Takes the files away from them, as the end of their process would.
    func end() {
        for store in stores.withLock({ $0 }) {
            store.queue.sync {
                store.disk.lock = nil
                store.disk.generation = nil
                store.disk.leftovers = []
                store.disk.loaded = true
                store.disk.problem = .unreadable
            }
        }
        stores.withLock { $0 = [] }
    }
}

/// A directory and keys, and stores on them, one after the other.
struct Place: Sendable {
    let directory = temporary.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let keys = MemoryKeyKeeper()
    let clock = Clock()
    let running = Running()

    /// A store beside those that are there.
    func another(_ limits: HistoryStore.Limits = .init(), patience: HistoryStore.Patience = .init()) -> HistoryStore {
        HistoryStore(
            directory: directory, keys: keys, seed: seed, limits: limits, patience: patience,
            now: { [clock] in clock.time.withLock { $0 } })
    }

    /// The store of a process that is started when the one before it has ended.
    func store(
        _ limits: HistoryStore.Limits = .init(), patience: HistoryStore.Patience = .init(), start: Bool = true
    ) -> HistoryStore {
        let store = another(limits, patience: patience)
        running.start(store)
        if start { store.start() }
        return store
    }

    /// A new store, after it has loaded.
    func reopen(
        _ limits: HistoryStore.Limits = .init(), patience: HistoryStore.Patience = .init()
    ) async -> HistoryStore {
        let store = store(limits, patience: patience)
        await store.flush()
        return store
    }

    func remove() {
        running.end()
        try? FileManager.default.removeItem(at: directory)
    }

    var currentID: [UInt8]? {
        (try? String(contentsOf: directory.appending(path: "current"), encoding: .utf8)).flatMap { Hex.id($0) }
    }
    var generation: URL { Generation.directory(directory, currentID ?? []) }
    var history: URL { Generation.historyURL(generation) }
    var journal: URL { Generation.journalURL(generation) }
    var key: DataKey? { keys.all.first { $0.id == currentID } }

    func frames() throws -> [Frame] {
        let data = try Data(contentsOf: history)
        return Frame.scan(data, try #require(key)).frames
    }

    /// Every file below the directory, with its bytes.
    func files() throws -> [String: Data] {
        var out: [String: Data] = [:]
        for name in try FileManager.default.subpathsOfDirectory(atPath: directory.path) {
            if let data = try? Data(contentsOf: directory.appending(path: name)) { out[name] = data }
        }
        return out
    }
}

/// Waits for something that the store does on its own a little later, up to half a minute.
func wait(until isDone: () -> Bool) async throws {
    for _ in 0..<3000 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
}

/// Adds in portions, as typing does over a longer time.
func add(_ entries: [Entry], to store: HistoryStore, portion: Int = 40) async {
    for start in stride(from: 0, to: entries.count, by: portion) {
        store.add(rows(Array(entries[start..<min(start + portion, entries.count)])))
    }
    await store.flush()
}

func all(_ store: HistoryStore) async throws -> [Sentence] {
    try await store.search(SearchQuery("", dictionary: dictionary), limit: .max).sentences
}

func texts(_ store: HistoryStore) async throws -> [String] { try await all(store).map(\.text) }

func find(_ text: String, in store: HistoryStore) async throws -> [Sentence] {
    try await store.search(SearchQuery(text, dictionary: dictionary), limit: .max).sentences
}

/// Whether either index in memory has this text.
func indexHolds(_ store: HistoryStore, _ text: String) -> Bool {
    let past = store.past
    let needle = Data(text.utf8)
    return [past.main, past.recent].contains { $0.withUnsafeBytes { Data($0) }.range(of: needle) != nil }
}

func flip(_ url: URL, at: Int) throws {
    var data = try Data(contentsOf: url)
    data[at] ^= 0x40
    try data.write(to: url)
}
