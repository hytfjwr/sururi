import Foundation
import SururiCore
import SururiStore

/// Readings of the examples in mozc's evaluation.tsv, as the keys that type them.
func examples(_ file: URL, _ dictionary: DictionaryFile) throws -> [(codes: Int, keys: [KeyPress])] {
    var out: [(codes: Int, keys: [KeyPress])] = []
    for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
        for field in line.split(separator: "\t") {
            guard let codes = Kana.encode(String(field)), codes.count > 1, codes.allSatisfy({ $0 >= 0x80 }) else { continue }
            let keys = codes.flatMap { dictionary.spelling($0) }
            out.append((codes.count, keys.map { KeyPress(.character($0)) }))
            break
        }
    }
    return out
}

func measureKeys(_ file: URL, _ folder: URL?) async throws {
    let dictionary = try openDictionary()
    let clock = ContinuousClock()
    let time = UInt32(Date().timeIntervalSince1970)
    let session = Session(dictionary: dictionary) { time }
    let examples = try examples(file, dictionary)
    if let folder {
        let store = try openStore(folder, now: time)
        store.start()
        await store.flush()
        // The last days have seen some of the examples, too.
        var rows: [UInt8] = []
        for example in examples.prefix(200) {
            for key in example.keys + [KeyPress(.space), KeyPress(.enter)] { rows += session.handle(key).rows }
        }
        let main = store.past.main
        session.past = Past(main: main, recent: (try? HistoryIndex.empty.adding(rows)) ?? .empty)
        say("%d records", store.count)
    }

    var typing: [Double] = []
    var short: [Double] = []
    var long: [Double] = []
    for example in examples {
        for key in example.keys { typing.append(clock.measure { _ = session.handle(key) }.milliseconds) }
        let conversion = clock.measure { _ = session.handle(KeyPress(.space)) }.milliseconds
        if example.codes <= 20 { short.append(conversion) }
        _ = session.cancel()
    }
    // Longer ones, made of several. Suggestions on the way there would take most of the time.
    session.settings.suggests = false
    for i in examples.indices {
        var keys: [KeyPress] = []
        var codes = 0
        for example in examples[i...] where codes + example.codes <= 60 {
            keys += example.keys
            codes += example.codes
            if codes > 55 { break }
        }
        for key in keys { _ = session.handle(key) }
        long.append(clock.measure { _ = session.handle(KeyPress(.space)) }.milliseconds)
        _ = session.cancel()
    }
    print("a key: \(spread(typing))")
    // Somebody may go on for long without converting.
    for length in [100, 200] {
        var times: [Double] = []
        for start in stride(from: 0, to: examples.count, by: 10) {
            session.settings.suggests = false
            var codes = 0
            for example in examples[start...] where codes < length {
                for key in example.keys { _ = session.handle(key) }
                codes += example.codes
            }
            session.settings.suggests = true
            for key in examples[start].keys.prefix(10) { times.append(clock.measure { _ = session.handle(key) }.milliseconds) }
            _ = session.cancel()
        }
        print("a key behind \(length) kana: \(spread(times))")
    }
    print("converting up to 20 kana: \(spread(short))")
    print("converting about 60 kana: \(spread(long))")
}

/// The time until a conversion is there, counted from the start of the process.
func measureFirst(_ reading: String, _ folder: URL?) async throws {
    let dictionary = try openDictionary()
    let time = UInt32(Date().timeIntervalSince1970)
    let store = try folder.map { try openStore($0, now: time) }
    store?.start()
    let session = Session(dictionary: dictionary) { time }
    if let store { session.past = store.past }
    for key in reading.utf8 { _ = session.handle(KeyPress(.character(key))) }
    let reply = session.handle(KeyPress(.space))
    let first = age()
    say("the first conversion after %.0f ms (%d phrases)", first, reply.marked.segments.count)
    if let store {
        await store.flush()
        say("the history of %d records after %.0f ms", store.count, age())
    }
}
