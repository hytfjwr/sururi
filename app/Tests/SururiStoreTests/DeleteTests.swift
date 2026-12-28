import Foundation
import Synchronization
import Testing
@testable import SururiStore

@Suite struct DeleteTests {
    private let entries = (0..<700).map { entry($0, padding: 55) }

    /// Whether no key that is still kept opens any part of an old history file.
    private func unreadable(_ history: Data, _ place: Place) -> Bool {
        let frames = Frame.scan(history, DataKey.random()).frames
        return !frames.isEmpty && place.keys.all.allSatisfy { key in frames.allSatisfy { $0.open(history, key) == nil } }
    }

    @Test func oneSentence() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store, portion: 1)
        let oldID = try #require(place.currentID)
        let oldHistory = try Data(contentsOf: place.history)
        let oldFolder = place.generation

        // One in a block and one that is still recent.
        for i in [3, 698] {
            let target = try #require(try await find(entries[i].text, in: store).first)
            #expect(target.text == entries[i].text && indexHolds(store, entries[i].text))
            try await store.delete(target)
            #expect(try await find(entries[i].text, in: store).isEmpty)
            #expect(!indexHolds(store, entries[i].text))
        }
        #expect(store.count == 698 && store.damaged == 0)
        #expect(place.keys.all.count == 1 && !place.keys.all.contains { $0.id == oldID })
        #expect(!FileManager.default.fileExists(atPath: oldFolder.path))
        #expect(unreadable(oldHistory, place))

        let again = await place.reopen()
        let kept = entries.enumerated().filter { $0.offset != 3 && $0.offset != 698 }.map(\.element.text)
        #expect(try await texts(again) == kept.reversed())
        #expect(!indexHolds(again, entries[3].text) && !indexHolds(again, entries[698].text))
        #expect(indexHolds(again, entries[4].text))
    }

    @Test func aPeriod() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store)
        let id = place.currentID
        // Nothing in the period: nothing happens.
        try await store.delete(from: 0, through: baseTime - 1)
        try await store.delete(from: baseTime + 10_000, through: .max)
        try await store.delete(from: 5, through: 1)
        #expect(place.currentID == id)

        try await store.delete(from: baseTime + 100, through: baseTime + 599)
        #expect(place.currentID != id && store.count == 200)
        let kept = (entries[..<100] + entries[600...]).map(\.text)
        #expect(try await texts(store) == kept.reversed())
        #expect(!indexHolds(store, entries[100].text) && !indexHolds(store, entries[599].text))
        let again = await place.reopen()
        #expect(try await texts(again) == kept.reversed())
        #expect(again.oldest == baseTime && !indexHolds(again, entries[300].text))
    }

    @Test func everything() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store)
        let history = try Data(contentsOf: place.history)
        try await store.deleteAll()
        #expect(store.count == 0 && store.size == 0 && store.oldest == nil)
        #expect(try await texts(store).isEmpty)
        #expect(!indexHolds(store, "番"))
        #expect(place.keys.all.isEmpty)
        #expect(try place.files().isEmpty)
        #expect(unreadable(history, place))

        await add([entry(1)], to: store)
        let again = await place.reopen()
        #expect(try await texts(again) == [entry(1).text])
    }

    @Test func aRecordAddedDuringARewriteStays() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store)
        let target = try await all(store)[0]
        let late = entry(9000)
        // The rewrite asks for its key on the store's queue.
        place.keys.state.withLock { $0.onCreate = { store.add(late.row) } }
        try await store.delete(target)
        place.keys.state.withLock { $0.onCreate = nil }
        await store.flush()

        #expect(store.count == 700 && indexHolds(store, late.text))
        #expect(try await texts(store).first == late.text)
        let again = await place.reopen()
        #expect(try await texts(again).first == late.text)
        #expect(again.count == 700 && again.damaged == 0)
    }

    @Test func aRewriteThatFailsChangesNothing() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store)
        let before = try place.files()
        place.keys.state.withLock { $0.failsCreate = true }
        await #expect(throws: MemoryKeyKeeper.Failure.self) { try await store.delete(from: 0, through: .max) }
        #expect(try place.files() == before)
        #expect(store.count == 700 && indexHolds(store, entries[0].text))

        // Failing after the key is made: the new files and the key go.
        place.keys.state.withLock { $0.failsCreate = false }
        let current = place.directory.appending(path: "current")
        let name = try Data(contentsOf: current)
        try FileManager.default.createDirectory(
            at: current.appendingPathExtension("tmp"), withIntermediateDirectories: false)
        await #expect(throws: StoreError.failed) { try await store.delete(from: 0, through: baseTime) }
        #expect(place.keys.all.count == 1)
        #expect(try Data(contentsOf: current) == name)
        try FileManager.default.removeItem(at: current.appendingPathExtension("tmp"))
        #expect(try place.files() == before)
        await add([entry(9000)], to: store)
        let again = await place.reopen()
        #expect(again.count == 701)
    }

    @Test func aSentenceFoundBeforeARewrite() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store)
        let found = try await all(store)
        let (first, second) = (found[10], found[20])
        try await store.delete(first)
        // Its number has changed with the files.
        try await store.delete(second)
        try await store.delete(second)
        #expect(store.count == 698)
        let left = try await texts(store)
        #expect(!left.contains(first.text) && !left.contains(second.text))
    }

    @Test func sentencesAcrossRecords() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        var first = entry(1)
        var second = entry(2)
        second.continues = true
        await add([entry(0), first], to: store)
        await add([second], to: store)
        let joined = first.text + second.text
        // Across the border of the two records.
        let across = "番" + second.text.prefix(2)
        var found = try await find(across, in: store)
        #expect(found.count == 1 && found[0].text == joined && found[0].count == 2 && found[0].time == first.time)

        // A rewrite keeps the newest sentence open for what carries it on.
        try await store.delete(try await all(store)[1])
        var third = entry(3)
        third.continues = true
        await add([third], to: store)
        let again = await place.reopen()
        found = try await find(across, in: again)
        #expect(found.count == 1 && found[0].count == 3 && found[0].text == joined + third.text)
        try await again.delete(found[0])
        #expect(again.count == 0)
        #expect(try await texts(again).isEmpty)

        // Losing the record in front of it, a record starts its own sentence.
        first.time = baseTime + 100
        second.time = baseTime + 200
        await add([entry(0), first, second], to: again)
        try await again.delete(from: first.time, through: first.time)
        let last = try await all(again)
        #expect(last.map(\.text) == [second.text, entry(0).text] && last.allSatisfy { $0.count == 1 })
    }

    @Test func beforeStarting() async throws {
        let place = Place()
        defer { place.remove() }
        await add([entry(0), entry(1)], to: place.store())
        let store = place.store(start: false)
        try await store.delete(from: baseTime, through: baseTime)
        #expect(try await texts(store) == [entry(1).text])
    }
}
