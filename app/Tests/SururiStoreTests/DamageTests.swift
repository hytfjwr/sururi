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

    @Test(arguments: ["key gone", "key unreadable", "history magic", "journal magic", "current", "history gone"])
    func whatCannotBeOpenedIsLeftAlone(_ how: String) async throws {
        let place = Place()
        defer { place.remove() }
        await add([entry(0), entry(1)], to: place.store())
        switch how {
        case "key gone": try place.keys.remove(try #require(place.currentID))
        case "key unreadable": place.keys.state.withLock { $0.unreadable = Set($0.keys.map(\.id)) }
        case "history magic": try flip(place.history, at: 0)
        case "journal magic": try flip(place.journal, at: 0)
        case "current": try Data("nothing".utf8).write(to: place.directory.appending(path: "current"))
        default: try FileManager.default.removeItem(at: place.history)
        }
        let before = try place.files()
        let keys = place.keys.all.map(\.id)

        let store = await place.reopen()
        #expect(store.state == .unreadable)
        await #expect(throws: StoreError.unreadable) { try await all(store) }
        await add([entry(2)], to: store)
        #expect(try await texts(store) == [entry(2).text])
        await #expect(throws: StoreError.unreadable) { try await store.delete(from: 0, through: .max) }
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
