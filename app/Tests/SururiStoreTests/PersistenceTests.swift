import Foundation
import Testing
@testable import SururiStore

@Suite struct PersistenceTests {
    @Test func writeAndReopen() async throws {
        let place = Place()
        defer { place.remove() }
        let entries = (0..<30).map { entry($0) }
        let store = place.store()
        await add(entries, to: store, portion: 1)
        #expect(store.state == .ready && store.count == 30 && store.oldest == baseTime && store.damaged == 0)
        #expect(store.size > 0)

        let again = await place.reopen()
        #expect(again.state == .ready && again.count == 30 && again.damaged == 0 && again.size == store.size)
        #expect(try await texts(again) == entries.reversed().map(\.text))
        #expect(indexHolds(again, entries[0].text) && indexHolds(again, entries[29].text))
    }

    @Test func nothingIsMadeBeforeTheFirstRecord() async throws {
        let place = Place()
        defer { place.remove() }
        let store = await place.reopen()
        #expect(store.state == .ready && store.count == 0 && store.oldest == nil)
        #expect(place.keys.all.isEmpty)
        #expect(try place.files().isEmpty)
        #expect(try await texts(store).isEmpty)
    }

    @Test func journalBecomesBlocksAtSentenceStarts() async throws {
        let place = Place()
        defer { place.remove() }
        // Sentences of three records each, about 200 bytes a record.
        let entries = (0..<1200).map {
            var e = entry($0, padding: 55)
            e.continues = $0 % 3 != 0
            return e
        }
        let store = place.store()
        await add(entries, to: store, portion: 1)

        let data = try Data(contentsOf: place.history)
        let key = try #require(place.key)
        var frames = try place.frames()
        #expect(frames.first?.kind == .dictionary)
        #expect(frames.removeFirst().open(data, key) == seed)
        #expect(frames.count >= 3 && frames.allSatisfy { $0.kind == .block })
        var next: UInt64 = 0
        for frame in frames {
            #expect(frame.first == next)
            next += UInt64(frame.records)
            let rows = try #require(Generation.rows(frame, data, key, seed))
            #expect(rows.count <= Generation.blockSize)
            #expect(Rows.records(rows).first?.continues == false)
            #expect(Rows.records(rows).count % 3 == 0)
        }
        let journal = try Data(contentsOf: place.journal)
        #expect(Format.u64(journal, Format.historyHeader) == next)

        let again = await place.reopen()
        let sentences = try await all(again)
        #expect(sentences.count == 400 && again.count == 1200 && again.damaged == 0)
        #expect(sentences.allSatisfy { $0.count == 3 })
        #expect(sentences.last?.text == entries[0..<3].map(\.text).joined())
    }

    /// Somebody types without a pause for a long time. The sentence is cut only at four blocks' length.
    @Test func aLongSentenceStaysInOnePiece() async throws {
        let place = Place()
        defer { place.remove() }
        let entries = (0..<1500).map {
            var e = entry($0, padding: 55)
            e.continues = $0 > 0
            return e
        }
        let store = place.store()
        await add(entries[..<1000].map { $0 }, to: store)
        #expect(rows(Array(entries[..<1000])).count > Generation.blockSize * 2)
        #expect(try await all(store).map(\.count) == [1000])
        let again = await place.reopen()
        #expect(try await all(again).map(\.count) == [1000] && again.damaged == 0)
        await add(entries[1000...].map { $0 }, to: again)
        let sentences = try await all(again)
        #expect(sentences.count == 2 && sentences.map(\.count).reduce(0, +) == 1500)
        #expect(sentences.reversed().map(\.text).joined() == entries.map(\.text).joined())
    }

    @Test func aHugeAdditionBecomesSeveralBlocks() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        store.add(rows((0..<2000).map { entry($0, padding: 40) }))
        await store.flush()
        #expect(try place.frames().count > 3)
        let again = await place.reopen()
        #expect(again.count == 2000 && again.damaged == 0)
    }

    @Test func filesAreClosedToOthersAndSayNothing() async throws {
        let place = Place()
        defer { place.remove() }
        // Long enough not to turn up in random bytes by chance.
        let long = Entry(reading: "するりのてすとのながいよみ", text: "長い読みの試験", time: baseTime)
        let entries = (0..<900).map { entry($0, padding: 30) }
        let store = place.store()
        await add([long] + entries + [long], to: store)
        #expect(try place.frames().count > 1)

        let files = try place.files()
        #expect(files.count == 3)
        var secrets = words.flatMap { [Data($0.0.utf8), Data($0.1.utf8)] }
        secrets += [Data(entries[899].text.utf8), Data(long.text.utf8), Data(Kana.encode(long.reading) ?? [])]
        for data in files.values {
            #expect(secrets.allSatisfy { data.range(of: $0) == nil })
        }
        for name in files.keys {
            let attributes = try FileManager.default.attributesOfItem(atPath: place.directory.appending(path: name).path)
            #expect(attributes[.posixPermissions] as? Int == 0o600)
        }
        for url in [place.directory, place.generation] {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            #expect(attributes[.posixPermissions] as? Int == 0o700)
        }
        var directory = place.directory
        directory.removeAllCachedResourceValues()
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func changesAreAnnounced() async {
        let place = Place()
        defer { place.remove() }
        let store = place.store(start: false)
        await confirmation(expectedCount: 1...) { confirm in
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                store.onChange = {
                    confirm()
                    store.onChange = nil
                    done.resume()
                }
                store.start()
            }
        }
        #expect(store.state == .ready)
    }

    @Test func aKeyThatCannotBeMadeKeepsTheRecordsInMemory() async throws {
        let place = Place()
        defer { place.remove() }
        place.keys.state.withLock { $0.failsCreate = true }
        let store = place.store()
        await add([entry(0), entry(1)], to: store, portion: 1)
        #expect(store.state == .failed && store.count == 2 && store.size == 0)
        #expect(try await texts(store) == [entry(1).text, entry(0).text])
        try await store.delete(try await all(store)[0])
        #expect(try await texts(store) == [entry(0).text] && !indexHolds(store, entry(1).text))

        place.keys.state.withLock { $0.failsCreate = false }
        // The system may ask the person for each try, so there is one a minute at most.
        await store.flush()
        #expect(store.state == .failed)
        place.clock.set(baseTime + 60)
        await store.flush()
        #expect(store.state == .ready)
        let again = await place.reopen()
        #expect(try await texts(again) == [entry(0).text])
    }

    /// Two processes on one history, as an update has for a moment.
    @Test func onlyOneProcessHasTheHistory() async throws {
        let place = Place()
        defer { place.remove() }
        let first = place.store()
        await add([entry(0)], to: first)
        let second = place.another()
        second.start()
        await add([entry(10)], to: second)
        #expect(second.state == .taken && second.count == 1)
        await #expect(throws: StoreError.taken) { try await second.delete(from: 0, through: .max) }
        await #expect(throws: StoreError.taken) { try await second.deleteAll() }
        // It suggests what has been typed there, and finds it.
        #expect(indexHolds(second, entry(10).text))
        #expect(try await texts(second) == [entry(10).text])
        await add([entry(1)], to: first)
        try await first.deleteAll()
        await add([entry(2)], to: first)
        await second.flush()
        #expect(second.state == .taken && first.count == 1)

        // The first one ends.
        let found = try await all(second)
        place.running.end()
        await add([entry(11)], to: second)
        #expect(second.state == .ready && second.count == 3)
        #expect(try await texts(second) == [11, 10, 2].map { entry($0).text })
        #expect([2, 10, 11].allSatisfy { indexHolds(second, entry($0).text) })
        // The record that was found before has another number now.
        try await second.delete(found[0])
        #expect(try await texts(second) == [11, 2].map { entry($0).text })
        place.running.start(second)
    }

    @Test func aProcessThatIsAboutToEndIsWaitedFor() async throws {
        let place = Place()
        defer { place.remove() }
        await add([entry(0)], to: place.store())
        // Longer than the slowest machine takes for this test, so that the end is what it waits for.
        let second = place.another(patience: .init(usual: 600))
        second.start()
        try await Task.sleep(for: .milliseconds(200))
        #expect(second.state == .loading)
        place.running.end()
        await second.flush()
        #expect(second.state == .ready && second.count == 1)
        place.running.start(second)
    }

    /// The process before took long to end, and nobody types any more.
    @Test func whatCouldNotBeSavedIsSavedLater() async throws {
        let place = Place()
        defer { place.remove() }
        await add([entry(0)], to: place.store())
        let second = place.another(patience: .init(usual: 0, retry: 0.02))
        await add([entry(1)], to: second)
        #expect(second.state == .taken)
        place.running.start(second)
        try await wait { second.state == .ready }
        #expect(second.count == 2)
        #expect(await place.reopen().count == 2)
    }

    /// A failure that says nothing about the files is over at some time.
    @Test func whatFailedIsTriedAgain() async throws {
        let place = Place()
        defer { place.remove() }
        await add((0..<3).map { entry($0) }, to: place.store())
        place.keys.state.withLock { $0.failsKeys = true }
        let store = place.store()
        // So many that they are merged before the history is there.
        await add((10..<10 + HistoryStore.mergeAt).map { entry($0) }, to: store)
        #expect(store.state == .failed)
        place.keys.state.withLock { $0.failsKeys = false }
        await add([entry(5000)], to: store)
        #expect(store.state == .failed && store.count == HistoryStore.mergeAt + 1)
        place.clock.set(baseTime + 60)
        await add([entry(5001)], to: store)
        #expect(store.state == .ready && store.count == HistoryStore.mergeAt + 5)
        #expect([0, 2, 10, 500, 5000, 5001].allSatisfy { indexHolds(store, entry($0).text) })
        let again = await place.reopen()
        #expect(again.count == HistoryStore.mergeAt + 5 && again.damaged == 0)
    }

    /// The person may have refused the key by mistake. Only looking at the history asks again.
    @Test func aKeyThatWasRefusedIsAskedForAgain() async throws {
        let place = Place()
        defer { place.remove() }
        await add([entry(0)], to: place.store())
        let id = try #require(place.currentID)
        place.keys.state.withLock { $0.unreadable = [id] }
        let store = await place.reopen()
        #expect(store.state == .locked)
        await add([entry(1)], to: store)
        // What can be found is not all, and the answer says so.
        let some = try await store.search(SearchQuery("", dictionary: dictionary), limit: 10)
        #expect(some.sentences.map(\.text) == [entry(1).text] && some.problem == .locked)

        place.keys.state.withLock { $0.unreadable = [] }
        place.clock.set(baseTime + 120)
        await add([entry(2)], to: store)
        #expect(store.state == .locked)
        let found = try await store.search(SearchQuery("", dictionary: dictionary), limit: 10)
        #expect(found.sentences.map(\.text) == [2, 1, 0].map { entry($0).text } && found.problem == nil)
        #expect(store.state == .ready)
    }

    /// What is not written before the process ends is lost, so everything is tried once more then.
    @Test(arguments: ["locked", "failed", "no first key", "taken"])
    func theLastTryBeforeTheEnd(_ how: String) async throws {
        let place = Place()
        defer { place.remove() }
        if how != "no first key" { await add([entry(0)], to: place.store()) }
        let id = place.currentID
        place.keys.state.withLock {
            switch how {
            case "locked": $0.unreadable = [id ?? []]
            case "failed": $0.failsKeys = true
            case "no first key": $0.failsCreate = true
            default: break
            }
        }
        // The one that is to end while the other still has the history.
        let patience = HistoryStore.Patience(usual: 0.1, last: 600)
        let store = how == "taken" ? place.another(patience: patience) : place.store()
        store.start()
        await add([entry(1), entry(2)], to: store, portion: 1)
        #expect(store.state != .ready && store.count == 2)

        place.keys.state.withLock { ($0.unreadable, $0.failsKeys, $0.failsCreate) = ([], false, false) }
        // It is a moment later only.
        await store.flush()
        #expect(store.state != .ready)
        if how == "taken" {
            // It takes longer than anybody waits at other times.
            DispatchQueue.global().asyncAfter(deadline: .now() + patience.usual + 0.7) { place.running.end() }
        }
        await store.close()
        #expect(store.state == .ready)
        place.running.start(store)
        let again = await place.reopen()
        #expect(try await texts(again) == (id == nil ? [2, 1] : [2, 1, 0]).map { entry($0).text })
    }

    /// Without anything to save, nobody is asked for the key again.
    @Test func theEndWithoutAnythingToSave() async throws {
        let place = Place()
        defer { place.remove() }
        await add([entry(0)], to: place.store())
        place.keys.state.withLock { [id = place.currentID] in $0.unreadable = [id ?? []] }
        let store = await place.reopen()
        place.keys.state.withLock { $0.unreadable = [] }
        await store.close()
        #expect(store.state == .locked)
    }
}
