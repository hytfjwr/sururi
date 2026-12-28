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
        await store.flush()
        #expect(store.state == .ready)
        let again = await place.reopen()
        #expect(try await texts(again) == [entry(0).text])
    }
}
