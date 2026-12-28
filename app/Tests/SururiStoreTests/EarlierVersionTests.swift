import CryptoKit
import Foundation
import Testing
@testable import SururiStore

/// Histories that earlier versions have written. An update must not lose them.
///
/// `Fixtures/history-1` was made with the first version that people could install: made-up sentences
/// typed one after the other, one of them deleted, and five more. Its key is 32 times the number 2.
@Suite struct EarlierVersionTests {
    private static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "Fixtures/history-1")

    /// The sentences that the version itself found, newest first.
    private func expected() throws -> [(time: UInt32, count: Int, text: String)] {
        try String(contentsOf: Self.fixture.appending(path: "sentences.txt"), encoding: .utf8)
            .split(separator: "\n").map {
                let parts = $0.split(separator: " ", maxSplits: 2)
                return (try #require(UInt32(parts[0])), try #require(Int(parts[1])), String(parts[2]))
            }
    }

    private func place() throws -> Place {
        let place = Place()
        let id = [UInt8](repeating: 2, count: DataKey.idLength)
        try Files.makeDirectory(place.directory)
        for name in ["current", Hex.string(id)] {
            try FileManager.default.copyItem(
                at: Self.fixture.appending(path: name), to: place.directory.appending(path: name))
        }
        let key = SymmetricKey(data: [UInt8](repeating: 2, count: 32))
        place.keys.state.withLock { $0.keys = [DataKey(id: id, key: key)] }
        place.clock.set(1_800_200_000)
        return place
    }

    @Test func everythingIsThere() async throws {
        let place = try place()
        defer { place.remove() }
        let expected = try expected()
        #expect(expected.count == 34)
        #expect(try place.frames().count == 2)
        let store = await place.reopen()
        #expect(store.state == .ready && store.damaged == 0 && store.count == expected.reduce(0) { $0 + $1.count })
        let found = try await all(store)
        #expect(found.map(\.text) == expected.map(\.text))
        #expect(found.map(\.time) == expected.map(\.time) && found.map(\.count) == expected.map(\.count))
        for (query, text) in [("rust", "このアプリケーションはRustで書いてあります。"), ("としょかん", "図書館で調べる。")] {
            #expect(try await find(query, in: store).map(\.text) == [text])
        }
        #expect(indexHolds(store, "公園") && indexHolds(store, "Swift"))
    }

    @Test func itGoesOn() async throws {
        let place = try place()
        defer { place.remove() }
        var expected = try expected().map(\.text)
        let store = await place.reopen()
        // One from the journal and one from the block, each with a rewrite.
        for i in [20, 2] {
            try await store.delete(try await all(store)[i])
            expected.remove(at: i)
        }
        await add([entry(0)], to: store)
        expected.insert(entry(0).text, at: 0)
        #expect(try await texts(store) == expected)
        let again = await place.reopen()
        #expect(try await texts(again) == expected && again.damaged == 0)
    }
}
