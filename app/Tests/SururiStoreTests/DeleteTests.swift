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

    /// Two sentences with the same text and time, which only their places tell apart.
    @Test func theOneThatWasChosenAndNoOther() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        let same = Entry(reading: "かいぎ", text: "会議", time: baseTime)
        await add([same, entry(1), same, entry(2), same, entry(3)], to: store)
        let found = try await all(store)
        #expect(found.map(\.text) == [entry(3).text, "会議", entry(2).text, "会議", entry(1).text, "会議"])
        try await store.delete(found[0])
        try await store.delete(found[3])
        #expect(try await texts(store) == ["会議", entry(2).text, entry(1).text, "会議"])
        // What is gone stays gone, and takes nothing else with it.
        try await store.delete(found[3])
        try await store.delete(found[0])
        #expect(store.count == 4)
        try await store.delete(found[5])
        #expect(try await texts(store) == ["会議", entry(2).text, entry(1).text])
    }

    /// While no key can be made the records are only in memory, and numbered there.
    @Test func aSentenceThatIsNotOnDiskYet() async throws {
        let place = Place()
        defer { place.remove() }
        place.keys.state.withLock { $0.failsCreate = true }
        let store = place.store()
        await add((0..<6).map { entry($0) }, to: store)
        let found = try await all(store)
        try await store.delete(found[5])
        try await store.delete(found[1])
        #expect(try await texts(store) == [5, 3, 2, 1].map { entry($0).text })
        // Then there are files.
        place.keys.state.withLock { $0.failsCreate = false }
        place.clock.set(baseTime + 60)
        await store.flush()
        #expect(place.currentID != nil)
        try await store.delete(found[2])
        #expect(try await texts(store) == [5, 2, 1].map { entry($0).text })
    }

    /// A sentence that has gone on since it was found is no longer the one that was shown.
    @Test func whatWasAddedToASentenceStays() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add([entry(0), entry(1)], to: store)
        let found = try await all(store)
        var more = entry(2)
        more.continues = true
        await add([more], to: store)
        try await store.delete(found[1])
        try await store.delete(found[0])
        let left = try await all(store)
        #expect(left.map(\.text) == [more.text] && left[0].count == 1)
    }

    @Test func aSentenceOfAHistoryThatIsGone() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add([entry(0), entry(1)], to: store)
        let found = try await all(store)
        try await store.deleteAll()
        await add([entry(5), entry(6)], to: store)
        for sentence in found { try await store.delete(sentence) }
        #expect(try await texts(store) == [entry(6).text, entry(5).text])
    }

    /// Everything is deleted, but the files cannot be removed.
    @Test func everythingButTheFiles() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store)
        let old = place.generation
        #expect(chmod(old.path, 0o500) == 0)
        try await store.deleteAll()
        #expect(store.count == 0 && store.state == .ready && store.hasLeftovers && place.keys.all.isEmpty)
        #expect(!indexHolds(store, "番"))
        #expect(FileManager.default.fileExists(atPath: Generation.historyURL(old).path))

        // Records go on in files of their own, and what is left does not come back.
        await add([entry(9000)], to: store)
        #expect(store.count == 1 && place.generation != old)
        let again = await place.reopen(patience: .init(retry: 0.02))
        #expect(try await texts(again) == [entry(9000).text] && again.hasLeftovers)
        #expect(chmod(old.path, 0o700) == 0)
        // It is tried again, though nobody types.
        try await wait { !again.hasLeftovers }
        #expect(!FileManager.default.fileExists(atPath: old.path) && again.count == 1)
    }

    /// Nothing at all could be removed but the file that says which files are the history.
    @Test func everythingButTheKeyAndTheFiles() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store)
        let old = place.generation
        #expect(chmod(old.path, 0o500) == 0)
        place.keys.state.withLock { $0.failsRemove = true }
        try await store.deleteAll()
        #expect(store.count == 0 && store.hasLeftovers && place.currentID == nil)
        // With its key still there it could be read, so nobody but the person decides.
        let again = await place.reopen()
        #expect(again.state == .unreadable && again.count == 0)
        #expect(chmod(old.path, 0o700) == 0)
        place.keys.state.withLock { $0.failsRemove = false }
        try await again.deleteAll()
        #expect(again.state == .ready && !again.hasLeftovers && place.keys.all.isEmpty)
        #expect(try place.files().isEmpty)
    }

    /// The same, but it could be removed again before the process ends.
    @Test func theLastTryToRemoveEverything() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add([entry(0)], to: store)
        let old = place.generation
        #expect(chmod(old.path, 0o500) == 0)
        place.keys.state.withLock { $0.failsRemove = true }
        try await store.deleteAll()
        #expect(chmod(old.path, 0o700) == 0)
        place.keys.state.withLock { $0.failsRemove = false }
        await store.flush()
        #expect(store.hasLeftovers && place.keys.all.count == 1)
        await store.close()
        #expect(!store.hasLeftovers && place.keys.all.isEmpty && !FileManager.default.fileExists(atPath: old.path))
        #expect(await place.reopen().state == .ready)
    }

    /// The old key of a rewrite cannot be removed at once.
    @Test func aKeyThatStays() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store(patience: .init(retry: 0.02))
        await add(entries, to: store)
        let old = place.currentID
        place.keys.state.withLock { $0.failsRemove = true }
        try await store.delete(try await all(store)[3])
        #expect(store.count == 699 && store.state == .ready && store.hasLeftovers && place.keys.all.count == 2)
        place.keys.state.withLock { $0.failsRemove = false }
        try await wait { !store.hasLeftovers }
        #expect(place.keys.all.count == 1 && place.keys.all[0].id != old)
    }

    /// The process ends before the old key can be removed. The next one still knows that it has to go.
    @Test(arguments: [false, true]) func aKeyThatStaysUntilTheNextStart(_ isAll: Bool) async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store)
        let old = place.generation
        place.keys.state.withLock { $0.failsRemove = true }
        if isAll { try await store.deleteAll() } else { try await store.delete(try await all(store)[3]) }
        #expect(store.hasLeftovers && place.keys.all.count == (isAll ? 1 : 2))
        #expect(!FileManager.default.fileExists(atPath: Generation.historyURL(old).path))
        #expect(!FileManager.default.fileExists(atPath: Generation.journalURL(old).path))
        #expect(await place.reopen().hasLeftovers)

        place.keys.state.withLock { $0.failsRemove = false }
        let again = await place.reopen()
        #expect(again.state == .ready && !again.hasLeftovers && again.count == (isAll ? 0 : 699))
        #expect(place.keys.all.count == (isAll ? 0 : 1) && !FileManager.default.fileExists(atPath: old.path))
    }

    /// A keychain that does not answer keeps nothing from being deleted.
    @Test(arguments: [false, true]) func everythingWithoutAListOfTheKeys(_ failsRemove: Bool) async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store)
        place.keys.state.withLock {
            $0.failsIDs = true
            $0.failsRemove = failsRemove
        }
        try await store.deleteAll()
        #expect(try place.files().isEmpty && store.count == 0 && !indexHolds(store, "番"))
        #expect(store.hasLeftovers == failsRemove && place.keys.all.count == (failsRemove ? 1 : 0))

        place.keys.state.withLock {
            $0.failsIDs = false
            $0.failsRemove = false
        }
        let again = await place.reopen()
        #expect(again.state == .ready && again.count == 0 && place.keys.all.isEmpty)
    }

    @Test func nothingIsDeletedIfTheFirstStepFails() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add([entry(0)], to: store)
        let before = try place.files()
        #expect(chmod(place.directory.path, 0o500) == 0)
        await #expect(throws: StoreError.failed) { try await store.deleteAll() }
        #expect(chmod(place.directory.path, 0o700) == 0)
        #expect(try place.files() == before && store.count == 1 && indexHolds(store, entry(0).text))
        await add([entry(1)], to: store)
        #expect(await place.reopen().count == 2)
    }

    /// What carries on a sentence that has been deleted does not join the one before.
    @Test(arguments: [true, false]) func goingOnAfterADeletion(_ isOnDisk: Bool) async throws {
        let place = Place()
        defer { place.remove() }
        place.keys.state.withLock { $0.failsCreate = !isOnDisk }
        let store = place.store()
        await add([entry(8), entry(0), entry(1)], to: store)
        for i in [0, 1] { try await store.delete(try await all(store)[i]) }
        var more = [entry(2), entry(3)]
        more[0].continues = true
        more[1].continues = true
        await add(more, to: store, portion: 1)
        #expect(try await texts(store) == [more.map(\.text).joined(), entry(0).text])

        // An older one is no reason to cut.
        try await store.delete(try await all(store)[1])
        more[0] = entry(4)
        more[0].continues = true
        await add([more[0]], to: store)
        #expect(try await texts(store) == [[2, 3, 4].map { entry($0).text }.joined()])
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
