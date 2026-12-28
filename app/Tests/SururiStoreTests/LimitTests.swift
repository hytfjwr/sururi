import Foundation
import Testing
@testable import SururiStore

@Suite struct LimitTests {
    @Test func aCountIsKeptWhenItMatters() async throws {
        let place = Place()
        defer { place.remove() }
        await add((0..<1005).map { entry($0) }, to: place.store())
        let id = place.currentID
        // 0.5% too many.
        let store = await place.reopen(.init(count: 1000))
        #expect(store.count == 1005 && place.currentID == id)
        await add((1005..<1010).map { entry($0) }, to: store)
        #expect(place.currentID == id)
        // Applied once a day and when the limits change.
        store.limits = .init(count: 1000)
        await store.flush()
        #expect(store.count == 1000 && place.currentID != id)
        #expect(try await texts(store).last == entry(10).text)
        #expect(!indexHolds(store, entry(9).text))
    }

    @Test func aDayLaterTheyAreAppliedAgain() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store(.init(count: 10))
        await add((0..<20).map { entry($0) }, to: store, portion: 1)
        #expect(store.count == 20)
        place.clock.set(baseTime + 86400)
        await add([entry(20)], to: store)
        #expect(store.count == 10)
        #expect(try await texts(store) == (11...20).reversed().map { entry($0).text })
    }

    @Test func anAge() async throws {
        let place = Place()
        defer { place.remove() }
        await add((0..<1000).map { entry($0, padding: 55) }, to: place.store())
        let id = place.currentID
        place.clock.set(baseTime + 2000)
        let kept = await place.reopen(.init(seconds: 2000))
        #expect(kept.count == 1000 && place.currentID == id)
        kept.limits = .init(seconds: 1400)
        await kept.flush()
        #expect(kept.count == 400 && kept.oldest == baseTime + 600 && place.currentID != id)

        place.clock.set(baseTime + 100_000)
        let none = await place.reopen(.init(seconds: 10))
        #expect(none.count == 0 && none.state == .ready)
        #expect(try await texts(none).isEmpty)
    }

    @Test func theDictionaryIsChosenFromTheHistory() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add((0..<4999).map { entry($0) }, to: store)
        let id = place.currentID
        await add([entry(4999)], to: store)
        #expect(place.currentID != id && store.count == 5000 && place.keys.all.count == 1)
        let data = try Data(contentsOf: place.history)
        let dictionary = try place.frames()[0].open(data, try #require(place.key))
        #expect(dictionary != nil && dictionary != seed && (dictionary?.count ?? 0) <= 32768)

        let next = place.currentID
        await add([entry(5000)], to: store)
        #expect(place.currentID == next)
        let again = await place.reopen()
        #expect(again.count == 5001 && again.damaged == 0)
        #expect(try await texts(again) == (0...5000).reversed().map { entry($0).text })
    }
}
