import Foundation
import Testing
@testable import SururiStore

@Suite struct DamageTests {
    /// Three blocks and some rows in the journal.
    private let entries = (0..<1100).map { entry($0, padding: 55) }

    private func filled() async throws -> Place {
        let place = Place()
        await add(entries, to: place.store())
        #expect(try place.frames().count >= 4)
        return place
    }

    /// The store loads with `lost` records less, and can go on.
    private func check(_ place: Place, lost: Int, damaged: ClosedRange<Int> = 1...1) async throws {
        let store = await place.reopen()
        #expect(store.state == .ready)
        #expect(damaged.contains(store.damaged))
        #expect(store.count == entries.count - lost)
        let found = try await texts(store)
        #expect(found.count == entries.count - lost && Set(found).isSubset(of: Set(entries.map(\.text))))
        #expect(found.first == entries.last?.text)

        await add([entry(5000)], to: store)
        let again = await place.reopen()
        #expect(again.count == entries.count - lost + 1)
        #expect(try await texts(again).first == entry(5000).text)
    }

    @Test func aFlippedByteInABlock() async throws {
        let place = try await filled()
        defer { place.remove() }
        let frame = try place.frames()[2]
        try flip(place.history, at: frame.offset + Format.frameHeader + 50)
        try await check(place, lost: frame.records)
    }

    @Test func aFlippedByteInTheLastBlock() async throws {
        let place = try await filled()
        defer { place.remove() }
        let frame = try #require(try place.frames().last)
        try flip(place.history, at: frame.offset + Format.frameHeader + 50)
        try await check(place, lost: frame.records)
    }

    @Test func aFlippedByteInAFrameHeader() async throws {
        // In the length (both ways), the number of the first record and the number of records.
        for (byte, damaged) in [(4, 1...2), (6, 1...2), (8, 1...2), (16, 1...2), (0, 1...2)] {
            let place = try await filled()
            defer { place.remove() }
            let frame = try place.frames()[2]
            try flip(place.history, at: frame.offset + byte)
            try await check(place, lost: frame.records, damaged: damaged)
        }
    }

    /// The length of a block says that it goes on to the end of the file.
    @Test func aLengthThatTakesInAllThatFollows() async throws {
        let place = try await filled()
        defer { place.remove() }
        let frame = try place.frames()[1]
        var data = try Data(contentsOf: place.history)
        var length: [UInt8] = []
        length.appendU32(UInt32(data.count - frame.offset - Format.frameHeader))
        data.replaceSubrange(frame.offset + 4..<frame.offset + 8, with: length)
        try data.write(to: place.history)
        try await check(place, lost: frame.records, damaged: 1...2)
    }

    @Test func aFlippedByteInTheDictionary() async throws {
        let place = try await filled()
        defer { place.remove() }
        let frames = try place.frames()
        try flip(place.history, at: frames[0].offset + Format.frameHeader + 3)
        let inBlocks = frames.dropFirst().reduce(0) { $0 + $1.records }

        let store = await place.reopen()
        // Blocks that lean on the dictionary are lost; the journal is not.
        #expect(store.state == .ready && store.damaged >= 2)
        #expect(store.count >= entries.count - inBlocks && store.count < entries.count)
        #expect(try await texts(store).first == entries.last?.text)

        // Blocks written from now on do without and can be read.
        let kept = store.count
        let more = (2000..<2800).map { entry($0, padding: 55) }
        await add(more, to: store)
        let again = await place.reopen()
        #expect(again.count == kept + more.count)
        #expect(try await texts(again).first == more.last?.text)
        #expect(try place.frames().count > frames.count)
    }

    @Test func aFlippedByteInAJournalEntry() async throws {
        let place = try await filled()
        defer { place.remove() }
        try flip(place.journal, at: Format.journalHeader + 4 + 20)
        try await check(place, lost: 1)
    }

    /// The entries of a journal: where each starts and ends.
    private func places(_ journal: Data) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var at = Format.journalHeader
        while let end = JournalEntry.end(journal, at: at) {
            out.append(at..<end)
            at = end
        }
        return out
    }

    /// The entries behind a damaged length are not lost, wherever it points.
    @Test func aDamagedLengthInTheJournal() async throws {
        let some = (0..<30).map { entry($0) }
        // The last three make a length that no entry has.
        for (byte, bit) in [(0, 0x01), (0, 0x40), (1, 0x01), (1, 0x80), (0, 0x20), (2, 0x01), (3, 0x80)] as [(Int, UInt8)] {
            for damaged in [[0], [7], [7, 8], [3, 12, 28], [29]] {
                let place = Place()
                defer { place.remove() }
                await add(some, to: place.store())
                var data = try Data(contentsOf: place.journal)
                let places = places(data)
                #expect(places.count == 30)
                for i in damaged { data[places[i].lowerBound + byte] ^= bit }
                try data.write(to: place.journal)
                let last = Int(Format.u32(data, places[29].lowerBound))

                let store = await place.reopen()
                let left = some.indices.filter { !damaged.contains($0) }.map { some[$0].text }
                #expect(try await texts(store) == left.reversed(), "byte \(byte), entries \(damaged)")
                // One at the very end that only goes too far cannot be told from a torn write.
                let looksTorn = last > places[29].count - 4 && last <= Format.maxEntry
                #expect(store.damaged == damaged.count - (looksTorn ? 1 : 0), "byte \(byte), entries \(damaged)")
                await add([entry(500)], to: store)
                let again = await place.reopen()
                #expect(try await texts(again) == [entry(500).text] + left.reversed() && again.damaged <= 1)
            }
        }
    }

    /// A part of the journal is overwritten, as with a bad place on the disk.
    @Test func manyEntriesInARow() async throws {
        let place = Place()
        defer { place.remove() }
        let some = (0..<200).map { entry($0) }
        await add(some, to: place.store())
        var data = try Data(contentsOf: place.journal)
        let places = places(data)
        let hole = places[50].lowerBound + 10..<places[90].lowerBound + 10
        data.replaceSubrange(hole, with: Data(count: hole.count))
        try data.write(to: place.journal)
        let store = await place.reopen()
        #expect(store.count == 159 && store.damaged == 41)
        #expect(try await texts(store) == (some[..<50] + some[91...]).reversed().map(\.text))
    }

    /// Everything that makes the record in front of one unreadable cuts the sentence there.
    @Test func aSentenceDoesNotGoOnFromWhatIsLost() async throws {
        let place = Place()
        defer { place.remove() }
        var some = (0..<4).map { entry($0) }
        for i in 1..<4 { some[i].continues = true }
        await add(some, to: place.store())
        try flip(place.journal, at: places(try Data(contentsOf: place.journal))[1].lowerBound)
        let store = await place.reopen()
        #expect(try await texts(store) == [some[2].text + some[3].text, some[0].text])
    }

    /// The number that the journal starts with is not sealed.
    @Test(arguments: [0, 1, 3, 7])
    func aDamagedNumberInTheJournal(byte: Int) async throws {
        let place = try await filled()
        defer { place.remove() }
        try flip(place.journal, at: Format.historyHeader + byte)
        try await check(place, lost: 0)
    }

    /// A bad place on the disk takes the start of the journal and some entries with it.
    @Test(arguments: [0, 20, 24, 32])
    func aHoleAtTheStartOfTheJournal(from: Int) async throws {
        let place = try await filled()
        defer { place.remove() }
        var data = try Data(contentsOf: place.journal)
        let places = places(data)
        #expect(places.count > 3)
        data.replaceSubrange(from..<places[2].lowerBound + 9, with: Data(count: places[2].lowerBound + 9 - from))
        try data.write(to: place.journal)
        let damaged = from < Format.journalHeader ? 4 : 3
        try await check(place, lost: 3, damaged: damaged...damaged)
    }

    /// Without entries nothing is lost with the start of the journal.
    @Test(arguments: [0, 10, 24, 31])
    func anEmptyJournalWithADamagedStart(byte: Int) async throws {
        let place = try await filled()
        defer { place.remove() }
        let inBlocks = try place.frames().dropFirst().reduce(0) { $0 + $1.records }
        try (try Data(contentsOf: place.journal)).prefix(Format.journalHeader).write(to: place.journal)
        try flip(place.journal, at: byte)
        let store = await place.reopen()
        #expect(store.state == .ready && store.count == inBlocks && store.damaged <= 1)
        await add([entry(5000)], to: store)
        #expect(await place.reopen().count == inBlocks + 1)
    }

    @Test func aHistoryThatIsCutWhileItIsUsed() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add(entries, to: store)
        let frames = try place.frames()
        #expect(truncate(place.history.path, off_t(frames[2].offset + 100)) == 0)
        let found = try await texts(store)
        #expect(found.count < entries.count && found.count >= frames[1].records)
        // What cannot be read now must not be left out for good.
        await #expect(throws: StoreError.failed) { try await store.delete(from: baseTime, through: baseTime) }
    }

    @Test func swappedBlocks() async throws {
        let place = try await filled()
        defer { place.remove() }
        let frames = try place.frames()
        let data = try Data(contentsOf: place.history)
        let (a, b) = (frames[1], frames[2])
        var swapped = data.prefix(a.offset)
        swapped += data[b.offset..<b.end]
        swapped += data[a.offset..<a.end]
        swapped += data[b.end...]
        try swapped.write(to: place.history)
        try await check(place, lost: 0)
    }

    @Test func aRepeatedBlockDoesNotDoubleItsRecords() async throws {
        let place = try await filled()
        defer { place.remove() }
        let frame = try place.frames()[1]
        var data = try Data(contentsOf: place.history)
        data += data[frame.offset..<frame.end]
        try data.write(to: place.history)
        try await check(place, lost: 0, damaged: 1...2)
    }

    @Test func randomDamageNeverCrashes() async throws {
        let place = try await filled()
        defer { place.remove() }
        let whole = try place.files()
        var random = Seeded(7)
        for round in 0..<60 {
            for (name, data) in whole { try data.write(to: place.directory.appending(path: name)) }
            let url = round % 2 == 0 ? place.history : place.journal
            var data = try Data(contentsOf: url)
            for _ in 0..<1 + round % 4 { data[Int.random(in: 0..<data.count, using: &random)] ^= 1 << (round % 8) }
            if round % 5 == 0 { data = data.prefix(Int.random(in: 0..<data.count, using: &random)) }
            try data.write(to: url)
            let store = await place.reopen()
            #expect(store.count <= entries.count)
            _ = try await texts(store)
        }
    }

    /// The start of a file is not sealed, but what follows is, and that can still be read.
    @Test(arguments: [0, 7, 8, 23])
    func aFlippedByteAtTheStart(byte: Int) async throws {
        for which in ["history", "journal"] {
            let place = try await filled()
            defer { place.remove() }
            try flip(which == "history" ? place.history : place.journal, at: byte)
            try await check(place, lost: 0)
        }
    }

    @Test(arguments: [
        "key gone", "key unreadable", "another key", "another history", "another journal", "current", "history gone",
    ])
    func whatCannotBeOpenedIsLeftAlone(_ how: String) async throws {
        let place = Place()
        defer { place.remove() }
        await add([entry(0), entry(1)], to: place.store())
        switch how {
        case "key gone": try place.keys.remove(try #require(place.currentID))
        case "key unreadable": place.keys.state.withLock { $0.unreadable = Set($0.keys.map(\.id)) }
        case "another key":
            place.keys.state.withLock { $0.keys = $0.keys.map { DataKey(id: $0.id, key: DataKey.random().key) } }
        case "another history": try Data(count: 5000).write(to: place.history)
        case "another journal": try Data(count: 5000).write(to: place.journal)
        case "current": try Data("nothing".utf8).write(to: place.directory.appending(path: "current"))
        default: try FileManager.default.removeItem(at: place.history)
        }
        let before = try place.files()
        let keys = place.keys.all.map(\.id)

        let store = await place.reopen()
        let problem = how == "key unreadable" ? StoreError.locked : .unreadable
        #expect(store.state == (problem == .locked ? .locked : .unreadable))
        await #expect(throws: problem) { try await all(store) }
        await add([entry(2)], to: store)
        #expect(try await texts(store) == [entry(2).text])
        await #expect(throws: problem) { try await store.delete(from: 0, through: .max) }
        // Nor does the last try before the end change anything.
        await store.close()
        #expect(try place.files() == before)
        #expect(place.keys.all.map(\.id) == keys)

        try await store.deleteAll()
        #expect(store.state == .ready && store.count == 0 && place.keys.all.isEmpty)
        #expect(try place.files().isEmpty)
        #expect(!indexHolds(store, entry(2).text))
        await add([entry(3)], to: store)
        let again = await place.reopen()
        #expect(again.state == .ready)
        #expect(try await texts(again) == [entry(3).text])
    }

    @Test func keysThatCannotBeListed() async throws {
        let place = Place()
        defer { place.remove() }
        await add([entry(0)], to: place.store())
        let before = try place.files()
        place.keys.state.withLock { $0.failsKeys = true }
        let store = await place.reopen()
        #expect(store.state == .failed)
        #expect(try place.files() == before)
        await #expect(throws: StoreError.failed) { try await store.delete(from: 0, through: .max) }
        await #expect(throws: StoreError.failed) { try await all(store) }
    }
}

/// Random numbers that are the same in every run.
struct Seeded: RandomNumberGenerator {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ z >> 30) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ z >> 27) &* 0x94D0_49BB_1331_11EB
        return z ^ z >> 31
    }
}
