import Foundation
import Testing
@testable import SururiStore

@Suite struct ConcurrencyTests {
    @Test func addingAtOnce() async throws {
        let place = Place()
        defer { place.remove() }
        await add((0..<3000).map { entry($0, padding: 20) }, to: place.store())

        let store = place.store(start: false)
        store.add(entry(9000).row)
        // Predictions have it before anything is loaded.
        #expect(indexHolds(store, entry(9000).text) && store.state == .loading)
        store.start()
        store.add(entry(9001).row)
        #expect(indexHolds(store, entry(9001).text))
        await store.flush()
        #expect(store.count == 3002)
        #expect(try await texts(store).prefix(3) == [entry(9001).text, entry(9000).text, entry(2999, padding: 20).text])
        #expect(indexHolds(store, entry(0, padding: 20).text) && indexHolds(store, entry(9000).text))

        let again = await place.reopen()
        #expect(again.count == 3002)
    }

    @Test func addBeforeStartOnANewHistory() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store(start: false)
        store.add(entry(0).row)
        store.start()
        await store.flush()
        let again = await place.reopen()
        #expect(try await texts(again) == [entry(0).text])
    }

    @Test func manyThreads() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        try await withThrowingTaskGroup { group in
            for thread in 0..<10 {
                group.addTask {
                    for i in 0..<200 {
                        let e = entry(thread * 1000 + i)
                        store.add(e.row)
                        _ = store.past
                        if i % 50 == 0 {
                            let found = try await find(e.text, in: store)
                            #expect(found.map(\.text).contains(e.text))
                        }
                    }
                }
            }
            try await group.waitForAll()
        }
        await store.flush()
        #expect(store.count == 2000 && store.state == .ready)
        for thread in 0..<10 {
            #expect(indexHolds(store, entry(thread * 1000).text) && indexHolds(store, entry(thread * 1000 + 199).text))
        }
        let again = await place.reopen()
        #expect(again.count == 2000 && again.damaged == 0)
        #expect(try await Set(texts(again)).count == 2000)
    }

    @Test func junkIsNotAdded() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        store.add([])
        store.add([1, 2, 3])
        await store.flush()
        #expect(store.count == 0 && store.state == .ready)
    }

    /// Random operations against a list in memory.
    @Test(arguments: [1, 2, 3, 4] as [UInt64])
    func againstAModel(_ round: UInt64) async throws {
        var random = Seeded(round)
        let place = Place()
        defer { place.remove() }
        var store = place.store()
        var model: [Entry] = []
        /// The newest record is gone.
        var isCut = false
        var number = 0
        /// What a search has found, perhaps some time ago, and the texts of the records in it.
        var found: [(sentence: Sentence, texts: Set<String>)] = []

        /// The records of each sentence.
        func sentences() -> [Range<Int>] {
            var out: [Range<Int>] = []
            for (i, e) in model.enumerated() {
                if e.continues, let last = out.popLast() {
                    out.append(last.lowerBound..<i + 1)
                } else {
                    out.append(i..<i + 1)
                }
            }
            return out
        }
        func delete(_ gone: (Int, Entry) -> Bool) {
            var broken = false
            var kept: [Entry] = []
            for (i, var e) in model.enumerated() {
                if gone(i, e) {
                    broken = true
                    continue
                }
                if broken { e.continues = false }
                broken = false
                kept.append(e)
            }
            model = kept
            if broken { isCut = true }
        }

        for _ in 0..<120 {
            switch Int.random(in: 0..<20, using: &random) {
            case 0..<10:
                // Sometimes enough for blocks.
                let count = Int.random(in: 0..<10, using: &random) == 0 ? 600 : Int.random(in: 1...3, using: &random)
                var more = (0..<count).map { _ in
                    number += 1
                    var e = entry(number, padding: Int.random(in: 0...60, using: &random))
                    e.continues = Int.random(in: 0..<3, using: &random) == 0
                    return e
                }
                store.add(rows(more))
                if isCut { more[0].continues = false }
                isCut = false
                model += more
            case 10, 11:
                if found.isEmpty || Int.random(in: 0..<3, using: &random) == 0 {
                    let expected = sentences().reversed()
                    let all = try await store.search(SearchQuery("", dictionary: dictionary), limit: .max).sentences
                    #expect(all.count == expected.count)
                    found = zip(all, expected).map { ($0, Set(model[$1].map(\.text))) }
                }
                guard let (sentence, texts) = found.randomElement(using: &random) else { break }
                try await store.delete(sentence)
                delete { _, e in texts.contains(e.text) }
            case 12:
                let from = baseTime + UInt32.random(in: 0...UInt32(number + 1), using: &random)
                let through = from + UInt32.random(in: 0...50, using: &random)
                try await store.delete(from: from, through: through)
                delete { _, e in (from...through).contains(e.time) }
            case 13:
                let limit = max(0, model.count - Int.random(in: 0...20, using: &random))
                store.limits = .init(count: limit)
                await store.flush()
                let excess = model.count - limit
                delete { i, _ in i < excess }
                store.limits = .init()
            case 14:
                await store.flush()
                store = place.store()
                found = []
                isCut = false
            default:
                await store.flush()
                #expect(store.count == model.count && store.damaged == 0 && store.state == .ready)
            }
        }
        await store.flush()
        for isAgain in [false, true] {
            if isAgain { store = await place.reopen() }
            let found = try await all(store)
            let expected = sentences().reversed()
            #expect(found.map(\.count) == expected.map(\.count))
            #expect(found.map(\.text) == expected.map { model[$0].map(\.text).joined() })
            #expect(found.map(\.time) == expected.map { model[$0.lowerBound].time })
            #expect(store.count == model.count)
            #expect(model.allSatisfy { indexHolds(store, $0.text) })
        }
    }
}
