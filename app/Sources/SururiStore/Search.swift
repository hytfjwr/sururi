import Foundation
import SururiEngine
import Synchronization

/// What the person looks for: terms that must all be in a sentence, each in its text or reading.
public struct SearchQuery: Sendable, Equatable {
    /// The needles as `hist.find` in the engine reads them.
    let bytes: [UInt8]

    private enum Kind: UInt8 { case reading = 0, surface = 1, surfaceLower = 2 }
    private static let maxNeedle = 255

    public init(_ text: String, dictionary: DictionaryFile) {
        var bytes: [UInt8] = []
        func needle(_ term: Int, _ kind: Kind, _ value: [UInt8]) {
            bytes += [UInt8(term), kind.rawValue, UInt8(value.count)]
            bytes += value
        }
        for (i, term) in text.split(whereSeparator: \.isWhitespace).prefix(255).enumerated() {
            // Letters and marks are found in either width.
            var surfaces = [Self.utf8(term.unicodeScalars)]
            for width in [Self.half, Self.full] {
                let surface = Self.utf8(term.unicodeScalars.map(width))
                if !surfaces.contains(surface) { surfaces.append(surface) }
            }
            for surface in surfaces {
                if surface.contains(where: Self.isLetter) {
                    needle(i, .surfaceLower, surface.map { Self.lowercased($0) })
                } else {
                    needle(i, .surface, surface)
                }
            }
            if let codes = Self.reading(term, dictionary) { needle(i, .reading, Array(codes.prefix(Self.maxNeedle))) }
        }
        self.bytes = bytes
    }

    /// As many whole characters as fit into a needle.
    private static func utf8(_ scalars: some Sequence<Unicode.Scalar>) -> [UInt8] {
        var out: [UInt8] = []
        for scalar in scalars {
            let next = Array(String(scalar).utf8)
            if out.count + next.count > maxNeedle { break }
            out += next
        }
        return out
    }

    /// Full-width letters, digits and marks are in the order of ASCII.
    private static let widening: UInt32 = 0xFEE0

    private static func full(_ c: Unicode.Scalar) -> Unicode.Scalar {
        (0x21...0x7E).contains(c.value) ? Unicode.Scalar(c.value + widening) ?? c : c
    }

    private static func half(_ c: Unicode.Scalar) -> Unicode.Scalar {
        (0x21 + widening...0x7E + widening).contains(c.value) ? Unicode.Scalar(c.value - widening) ?? c : c
    }

    private static func isLetter(_ c: UInt8) -> Bool { (0x41...0x5A).contains(c) || (0x61...0x7A).contains(c) }

    private static func lowercased(_ c: UInt8) -> UInt8 { (0x41...0x5A).contains(c) ? c + 32 : c }

    /// The codes to look for in readings, if the term is kana, a number or romaji that gives kana.
    private static func reading(_ term: Substring, _ dictionary: DictionaryFile) -> [UInt8]? {
        let scalars = term.unicodeScalars
        if scalars.allSatisfy(isKana) {
            var hiragana = String.UnicodeScalarView()
            for c in scalars {
                // Katakana is 0x60 above hiragana.
                if (0x30A1...0x30F6).contains(c.value), let lower = Unicode.Scalar(c.value - 0x60) {
                    hiragana.append(lower)
                } else {
                    hiragana.append(c)
                }
            }
            return Kana.encode(String(hiragana))
        }
        let keys = Array(term.utf8)
        guard keys.allSatisfy({ (0x21...0x7E).contains($0) }) else { return nil }
        // A number is typed as it is, whatever its digits look like in the text.
        if keys.allSatisfy({ (0x30...0x39).contains($0) || [0x2C, 0x2D, 0x2E].contains($0) }), keys.contains(where: { $0 >= 0x30 }) {
            return keys
        }
        var state: UInt8 = 0
        var codes: [UInt8] = []
        for key in keys {
            let step = dictionary.step(state, lowercased(key))
            state = step.state
            codes += step.codes
        }
        if dictionary.pending(state) == [UInt8(ascii: "n")] { codes += dictionary.flush(state) }
        return codes.contains { $0 >= 0x80 } ? codes : nil
    }

    private static func isKana(_ c: Unicode.Scalar) -> Bool {
        (0x3041...0x3096).contains(c.value) || (0x30A1...0x30F6).contains(c.value) || c == "ー"
    }
}

/// A sentence of the history: one record, or one and those that carry it on.
public struct Sentence: Sendable, Equatable {
    /// The number that the first record had when the sentence was found.
    public let first: UInt64
    /// How many records it has.
    public let count: Int
    /// Seconds since 1970 of the first record.
    public let time: UInt32
    public let text: String
    /// The parts of the text that the search found, in order.
    public let marks: [Range<String.Index>]
    /// How often the records had been numbered anew by then.
    let epoch: Int
}

public struct SearchResult: Sendable {
    /// Newest first.
    public let sentences: [Sentence]
    /// False if the limit cut the list off.
    public let isComplete: Bool
    /// Why these are not from the history on disk, but only what waits to be saved.
    public var problem: StoreError?
}

/// The records as they are at one moment. It stays good while the store goes on: the mapped file
/// outlives its name.
struct Snapshot: Sendable {
    var data = Data()
    /// Nil before there are files.
    var key: DataKey?
    var dictionary: [UInt8] = []
    var blocks: [Block] = []
    /// The rows that are not in a block.
    var tail: [UInt8] = []
    var tailFirst: UInt64 = 0
    var epoch = 0

    func rows(_ block: Block) -> [UInt8]? {
        guard let key else { return nil }
        return Generation.rows(block.frame, data, key, dictionary)
    }

    /// Threads for a search. Each leaves memory behind that the allocator does not give back, and
    /// these are fast enough.
    private static let workers = 4

    /// The sentences that match, newest first. Blocks are searched side by side, a wave at a time.
    func search(_ query: SearchQuery, limit: Int) throws -> SearchResult {
        let limit = max(0, limit)
        // One more than asked for tells whether there are more.
        let wanted = limit < Int(Int32.max) ? limit + 1 : limit
        var found: [Sentence] = []
        if !tail.isEmpty {
            found = sentences(try HistoryRows.find(query.bytes, rows: tail, limit: wanted), from: tailFirst)
        }
        var wave = Self.workers
        var left = blocks.count
        while left > 0, found.count < wanted {
            try Task.checkCancellation()
            let count = min(wave, left)
            let newest = left - 1
            let results = Mutex([[Sentence]](repeating: [], count: count))
            let remaining = wanted - found.count
            DispatchQueue.concurrentPerform(iterations: min(Self.workers, count)) { worker in
                for i in stride(from: worker, to: count, by: Self.workers) {
                    let block = blocks[newest - i]
                    guard let key, let packed = block.frame.open(data, key),
                          let out = try? HistoryRows.find(
                              query.bytes, block: packed, dictionary: dictionary, limit: remaining)
                    else { continue }
                    let some = sentences(out, from: block.frame.first)
                    results.withLock { $0[i] = some }
                }
            }
            for some in results.withLock({ $0 }) { found += some }
            left -= count
            wave = min(wave * 2, Self.workers * 16)
        }
        return SearchResult(sentences: Array(found.prefix(limit)), isComplete: found.count <= limit)
    }

    /// Reads a result of `hist.find` over rows that are numbered from `first`.
    private func sentences(_ out: [UInt8], from first: UInt64) -> [Sentence] {
        var sentences: [Sentence] = []
        var at = 0
        while at + 20 <= out.count {
            let start = at + 20
            let end = start + Int(out.u32(at + 12))
            let marks = (0..<Int(out.u32(at + 16))).map { end + $0 * 8 }
            let text = String(decoding: out[start..<end], as: UTF8.self)
            // The places are good only if nothing had to be repaired.
            let isWhole = text.utf8.count == end - start
            sentences.append(Sentence(
                first: first + UInt64(out.u32(at)), count: Int(out.u32(at + 4)), time: out.u32(at + 8), text: text,
                marks: isWhole ? marks.map { text.range(utf8: Int(out.u32($0)), Int(out.u32($0 + 4))) } : [],
                epoch: epoch))
            at = end + marks.count * 8
        }
        return sentences
    }
}

extension String {
    fileprivate func range(utf8 from: Int, _ to: Int) -> Range<String.Index> {
        let start = utf8.index(startIndex, offsetBy: from)
        return start..<utf8.index(start, offsetBy: to - from)
    }
}
