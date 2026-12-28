import Foundation
import Testing
@testable import SururiStore

/// What is left when the program stops in the middle of a write.
@Suite struct CrashTests {
    /// Adds the entries to a journal as the store does before it makes a block.
    private func append(_ entries: [Entry], to journal: inout Data, _ key: DataKey, from number: Int) throws {
        for (i, e) in entries.enumerated() {
            let sealed = try Format.seal(e.row, key, authenticating: Format.entryAAD(key, UInt64(number + i)))
            var bytes: [UInt8] = []
            bytes.appendU32(UInt32(sealed.count))
            journal.append(contentsOf: bytes + sealed)
        }
    }

    @Test func aJournalCutInAnEntry() async throws {
        let place = Place()
        defer { place.remove() }
        let entries = (0..<20).map { entry($0) }
        await add(entries, to: place.store(), portion: 1)
        let data = try Data(contentsOf: place.journal)
        try data.dropLast(10).write(to: place.journal)

        let store = await place.reopen()
        #expect(store.count == 19 && store.damaged == 0 && store.state == .ready)
        store.add(entry(20).row)
        await store.flush()
        let again = await place.reopen()
        #expect(again.damaged == 0)
        #expect(try await texts(again) == ([entry(20)] + entries.dropLast().reversed()).map(\.text))
    }

    /// A disk that was full for a moment, and a torn entry that could not be cut off.
    @Test(arguments: [1, 4, 10, 47, 57]) func anEntryThatWasWrittenAgain(_ written: Int) async throws {
        let place = Place()
        defer { place.remove() }
        let entries = (0..<20).map { entry($0) }
        await add(entries, to: place.store(), portion: 1)
        let whole = try Data(contentsOf: place.journal)
        var torn = whole
        try append([entry(20, padding: 9)], to: &torn, try #require(place.key), from: 20)
        torn = torn.prefix(whole.count + written)
        try append([entry(20), entry(21)], to: &torn, try #require(place.key), from: 20)
        try torn.write(to: place.journal)

        let store = await place.reopen()
        #expect(store.count == 22 && store.damaged == 0)
        #expect(try await texts(store) == (0..<22).reversed().map { entry($0).text })
        let again = await place.reopen()
        #expect(again.count == 22 && again.damaged == 0)
    }

    /// The journal as it was just before the switch to a block, and the files after the switch.
    private func switched(_ place: Place) async throws -> (entries: [Entry], oldJournal: Data) {
        let store = place.store()
        var entries: [Entry] = []
        var size = 0
        while true {
            let e = entry(entries.count, padding: 100)
            if size + e.row.count >= Generation.blockSize { break }
            size += e.row.count
            entries.append(e)
        }
        await add(entries, to: store)
        #expect(try place.frames().count == 1)
        var old = try Data(contentsOf: place.journal)
        let last = (entries.count..<entries.count + 2).map { entry($0, padding: 100) }
        try append(last, to: &old, try #require(place.key), from: entries.count)
        await add(last, to: store)
        entries += last
        #expect(try place.frames().count == 2)
        return (entries, old)
    }

    @Test func aBlockWrittenButTheJournalNotReplaced() async throws {
        let place = Place()
        defer { place.remove() }
        var (entries, old) = try await switched(place)
        try old.write(to: place.journal)

        let store = await place.reopen()
        #expect(store.count == entries.count && store.damaged == 0)
        #expect(try await texts(store) == entries.reversed().map(\.text))
        entries.append(entry(1000))
        await add([entry(1000)], to: store)
        let again = await place.reopen()
        #expect(again.damaged == 0)
        #expect(try await texts(again) == entries.reversed().map(\.text))
    }

    @Test func aBlockCutShort() async throws {
        let place = Place()
        defer { place.remove() }
        let (entries, old) = try await switched(place)
        try old.write(to: place.journal)
        let history = try Data(contentsOf: place.history)
        try history.dropLast(100).write(to: place.history)

        let store = await place.reopen()
        #expect(store.count == entries.count && store.damaged == 0)
        #expect(try await texts(store) == entries.reversed().map(\.text))
        await add([entry(1000)], to: store)
        let again = await place.reopen()
        #expect(again.damaged == 0 && again.count == entries.count + 1)
    }

    /// A power failure can keep the block and lose the newest entries of the journal.
    @Test func aJournalThatEndsInsideTheBlock() async throws {
        let place = Place()
        defer { place.remove() }
        let (entries, old) = try await switched(place)
        try old.prefix(old.count / 2).write(to: place.journal)
        let blocked = try place.frames()[1].records

        let store = await place.reopen()
        #expect(store.count == blocked && store.damaged == 0)
        await add([entry(1000)], to: store)
        let again = await place.reopen()
        #expect(again.damaged == 0 && again.count == blocked + 1)
        #expect(try await texts(again).first == entry(1000).text)
        #expect(entries.count > blocked)
    }

    @Test func leftoversOfARewriteAreRemoved() async throws {
        let place = Place()
        defer { place.remove() }
        await add([entry(0)], to: place.store())
        let current = try #require(place.currentID)
        // A generation that never became the current one.
        let key = try place.keys.create()
        _ = try Generation.create(place.directory, key: key, dictionary: seed)
        // And one that has been deleted, whose key cannot be read just now.
        let hidden = try place.keys.create()
        _ = try Generation.create(place.directory, key: hidden, dictionary: seed)
        place.keys.state.withLock { _ = $0.unreadable.insert(hidden.id) }

        place.keys.state.withLock { $0.failsRemove = true }
        let store = await place.reopen(patience: .init(retry: 0.02))
        #expect(store.count == 1 && store.state == .ready && store.hasLeftovers)
        #expect(place.keys.all.count == 3)
        place.keys.state.withLock { $0.failsRemove = false }
        try await wait { !store.hasLeftovers }
        #expect(!store.hasLeftovers && place.keys.all.map(\.id) == [current])
        for id in [key.id, hidden.id] {
            #expect(!FileManager.default.fileExists(atPath: Generation.directory(place.directory, id).path))
        }
    }

    /// Somebody moves the folder away to see whether that helps, and back again.
    @Test func aFolderThatWasSetAside() async throws {
        let place = Place()
        let aside = place.directory.appendingPathExtension("aside")
        defer {
            place.remove()
            try? FileManager.default.removeItem(at: aside)
        }
        await add([entry(0)], to: place.store())
        place.running.end()
        try FileManager.default.moveItem(at: place.directory, to: aside)

        let fresh = await place.reopen()
        #expect(fresh.state == .ready && fresh.count == 0)
        await add([entry(1)], to: fresh)
        #expect(await place.reopen().count == 1)

        place.running.end()
        try FileManager.default.removeItem(at: place.directory)
        try FileManager.default.moveItem(at: aside, to: place.directory)
        let back = await place.reopen()
        #expect(back.state == .ready)
        #expect(try await texts(back) == [entry(0).text])
    }

    @Test func aFirstStartThatDidNotFinish() async throws {
        let place = Place()
        defer { place.remove() }
        try Files.makeDirectory(place.directory)
        _ = try Generation.create(place.directory, key: try place.keys.create(), dictionary: seed)
        let store = await place.reopen()
        #expect(store.state == .ready && store.count == 0)
        #expect(try place.files().isEmpty)
    }

    @Test func aLostCurrentFileIsNotTakenForAFreshStart() async throws {
        let place = Place()
        defer { place.remove() }
        await add([entry(0)], to: place.store())
        try FileManager.default.removeItem(at: place.directory.appending(path: "current"))
        let before = try place.files()
        let store = await place.reopen()
        #expect(store.state == .unreadable)
        #expect(try place.files() == before)
    }
}
