import Foundation
import Testing
@testable import SururiStore

@Suite struct SearchTests {
    private func record(_ i: Int, _ reading: String, _ text: String) -> Entry {
        Entry(reading: reading, text: text, time: baseTime + UInt32(i))
    }

    private func filled() async -> Place {
        let place = Place()
        await add(
            [
                record(0, "かいぎのしりょう", "会議の資料"),
                record(1, "らーめんをたべた", "ラーメンを食べた"),
                record(2, "えーぴーあい", "Swift API"),
                record(3, "きょうはてんき", "今日は天気"),
                record(4, "かいだんをのぼる", "階段を上る"),
                record(5, "ほんをよむ", "本を読む"),
                record(6, "12がつ3.5", "１２月３．５"),
            ], to: place.store())
        return place
    }

    @Test(arguments: [
        ("会議", [0]), ("かいぎ", [0]), ("カイギ", [0]), ("kaigi", [0]), ("KAIGI", [0]), ("kaig", [4, 0]),
        ("ka", [4, 0]), ("ら-めん", [Int]()), ("ra-men", [1]), ("ラーメン", [1]), ("らーめん", [1]), ("hon", [5]),
        ("swift", [2]), ("SWIFT", [2]), ("api", [2]), ("会議 資料", [0]), ("会議　しりょう", [0]), ("会議 天気", []),
        ("てんき 今日", [3]), ("", [6, 5, 4, 3, 2, 1, 0]), ("   ", [6, 5, 4, 3, 2, 1, 0]), ("zzz", []), ("q", []),
        ("12", [6]), ("12gatu", [6]), ("3.5", [6]), ("13", []), ("-", [2, 1]), ("...", []),
        ("１２", [6]), ("12月", [6]), ("月3", [6]), ("Ｓｗｉｆｔ", [2]), ("ＡＰＩ　ｓｗｉｆｔ", [2]),
    ])
    func terms(_ text: String, _ expected: [Int]) async throws {
        let place = await filled()
        defer { place.remove() }
        let found = try await find(text, in: place.store())
        #expect(found.map { Int($0.time - baseTime) } == expected)
    }

    @Test(arguments: [
        ("議の", ["議の"]), ("SWIFT", ["Swift"]), ("WIF", ["wif"]), ("てんき", ["今日は天気"]), ("", []),
        ("天気 今日", ["今日", "天気"]), ("12月", ["１２月"]), ("ｗｉｆ", ["wif"]),
    ])
    func marks(_ text: String, _ expected: [String]) async throws {
        let place = await filled()
        defer { place.remove() }
        let found = try await find(text, in: place.store())
        #expect(found.last.map { sentence in sentence.marks.map { String(sentence.text[$0]) } } == expected)
    }

    private static let marksInEither: [(String, [Int])] = [
        ("\"", [2]), ("”", [2]), ("＂", [2]), ("'", [3]), ("’", [3]), ("`", [3]), ("~", [4]), ("〜", [4]), ("～", [4]), ("\\", [5]), ("￥", [5]),
        ("(", [6]), ("（", [6]),
    ]
    private static let lettersInEither: [(String, [Int])] = [
        ("abc", [0]), ("ABC", [0]), ("aBc", [0]), ("ａｂｃ", [0]), ("ＡＢＣ", [0]), ("bC", [0]), ("xyz", [1]), ("ＸＹＺ", [1]), ("ｃｂａ", []),
    ]

    /// In either width, as they are typed and as other apps write them.
    @Test(arguments: SearchTests.lettersInEither + SearchTests.marksInEither)
    func widths(_ text: String, _ expected: [Int]) async throws {
        let place = Place()
        defer { place.remove() }
        let texts = ["ＡｂＣ", "xYz", "”かっこ”", "‘a’", "A〜B", "￥100", "（笑）"]
        await add(texts.enumerated().map { record($0.offset, "い", $0.element) }, to: place.store())
        let found = try await find(text, in: place.store())
        #expect(found.map { Int($0.time - baseTime) } == expected)
    }

    /// As in the names of some files.
    @Test(arguments: ["か\u{3099}っこう", "カ\u{3099}ッコウ", "カ\u{3099}イト\u{3099}", "がっこう", "ガイド"])
    func voiceMarksOnTheirOwn(_ text: String) async throws {
        let place = Place()
        defer { place.remove() }
        await add([record(0, "がっこう", "学校"), record(1, "い", "ガイド"), record(2, "かっこう", "格好")], to: place.store())
        let found = try await find(text, in: place.store())
        #expect(found.map(\.text) == [text.contains("イ") ? "ガイド" : "学校"])
    }

    @Test func aMarkIsWhereTheLettersAre() async throws {
        let place = Place()
        defer { place.remove() }
        await add([record(0, "い", "！ＡＢＣ？ＡｂＣ"), record(1, "い", "ＡabcＢ")], to: place.store())
        let found = try await find("bc", in: place.store())
        #expect(found.map { sentence in sentence.marks.map { String(sentence.text[$0]) } } == [["bc"], ["ＢＣ", "ｂＣ"]])
    }

    @Test func longTerms() {
        let kana = SearchQuery(String(repeating: "か", count: 400), dictionary: dictionary).bytes
        // 85 characters of 3 bytes in the text, 255 codes in the reading.
        #expect(kana.count == 3 + 255 + 3 + 255)
        #expect(SearchQuery(String(repeating: "会", count: 200), dictionary: dictionary).bytes.count == 3 + 255)
        #expect(SearchQuery("", dictionary: dictionary).bytes.isEmpty)
        // 255 letters, and 85 of 3 bytes in the other width.
        #expect(SearchQuery(String(repeating: "!", count: 300), dictionary: dictionary).bytes.count == 3 + 255 + 3 + 255)
    }

    @Test func newestFirstAcrossBlocksAndJournal() async throws {
        let place = Place()
        defer { place.remove() }
        let entries = (0..<3000).map { entry($0, padding: 55) }
        let store = place.store()
        await add(entries, to: store)
        #expect(try place.frames().count > 5)

        let meetings = entries.enumerated().filter { $0.offset % words.count == 0 }.map(\.element.text)
        for query in ["会議", "かいぎ"] {
            let found = try await find(query, in: store)
            #expect(found.map(\.text) == meetings.reversed())
        }
        for limit in [0, 1, 7, meetings.count - 1, meetings.count, meetings.count + 1] {
            let result = try await store.search(SearchQuery("会議", dictionary: dictionary), limit: limit)
            #expect(result.sentences.map(\.text) == meetings.reversed().prefix(limit).map { $0 })
            #expect(result.isComplete == (limit >= meetings.count))
        }
        #expect(try await find(entries[1].text, in: store).map(\.text) == [entries[1].text])
        #expect(try await find("散歩会議", in: store).isEmpty)
    }

    @Test func aCancelledSearchStops() async throws {
        let place = Place()
        defer { place.remove() }
        let store = place.store()
        await add((0..<2000).map { entry($0, padding: 55) }, to: store)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await store.search(SearchQuery("見つからない", dictionary: dictionary), limit: 1)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
