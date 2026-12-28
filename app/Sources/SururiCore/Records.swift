/// A phrase of a commit, as a record of the history holds it. The head is the phrase without its
/// trailing particles.
struct Segment {
    var reading: [UInt8]
    var text: [UInt8]
    var readingHead: Int
    var textHead: Int
    /// It was committed as it was typed, without a conversion.
    var isDirect = false

    /// The reading is kept in small letters, as it is looked up.
    init(reading: [UInt8], text: [UInt8]) {
        self.reading = reading.map(Ascii.lower)
        self.text = text
        readingHead = reading.count
        textHead = text.count
    }

    /// The phrases of a candidate, or all of it as one if its parts do not add up.
    static func of(_ candidate: Candidate) -> [Segment] {
        var out: [Segment] = []
        var reading = 0
        var text = 0
        for part in candidate.parts {
            guard reading + part.reading <= candidate.reading.count, text + part.text <= candidate.text.count else { break }
            var segment = Segment(
                reading: Array(candidate.reading[reading..<reading + part.reading]),
                text: Array(candidate.text[text..<text + part.text]))
            if part.readingHead > 0 && part.readingHead <= part.reading { segment.readingHead = part.readingHead }
            if part.textHead > 0 && part.textHead <= part.text { segment.textHead = part.textHead }
            reading += part.reading
            text += part.text
            // A record holds no empty phrase. What one would hold goes to its neighbour.
            if let last = out.last,
               segment.reading.isEmpty || segment.text.isEmpty || last.reading.isEmpty || last.text.isEmpty
            {
                out[out.count - 1] = Segment(reading: last.reading + segment.reading, text: last.text + segment.text)
            } else {
                out.append(segment)
            }
        }
        if reading != candidate.reading.count || text != candidate.text.count {
            return [Segment(reading: candidate.reading, text: candidate.text)]
        }
        return out
    }
}

/// Writes records in the form that `hist.record` in the engine describes.
enum Records {
    static let continues: UInt8 = 1
    static let direct: UInt8 = 2
    /// Between the record before it and this one stands a space, or a full-width one.
    static let space: UInt8 = 4
    static let wideSpace: UInt8 = 8
    private static let maxSegments = 64
    private static let maxReading = 255

    /// The records of one commit, as many as it takes, or nothing if there is nothing to keep. `flags`
    /// tell how it follows the record before it.
    static func rows(_ segments: [Segment], time: UInt32, flags: UInt8) -> [UInt8] {
        guard segments.allSatisfy({ !$0.reading.isEmpty && !$0.text.isEmpty }) else { return [] }
        let segments = segments.flatMap(pieces)
        var rows: [UInt8] = []
        var from = 0
        while from < segments.count {
            var end = from
            var readings = 0
            let isDirect = segments[from].isDirect
            while end < segments.count, end - from < maxSegments, readings + segments[end].reading.count <= maxReading,
                  segments[end].isDirect == isDirect
            {
                readings += segments[end].reading.count
                end += 1
            }
            let some = segments[from..<end]
            let length = some.reduce(8) { $0 + 6 + $1.reading.count + $1.text.count }
            guard length <= 0xFFFF else { return [] }
            rows.appendU16(length)
            rows.append((from == 0 ? flags : continues) | (isDirect ? direct : 0))
            rows.append(UInt8(some.count))
            rows.appendU32(time)
            for segment in some {
                rows.append(UInt8(segment.reading.count))
                rows.append(UInt8(segment.readingHead))
                rows.appendU16(segment.text.count)
                rows.appendU16(segment.textHead)
            }
            for segment in some { rows += segment.reading }
            for segment in some { rows += segment.text }
            from = end
        }
        return rows
    }

    /// The reading of a text in letters is its keys, and they can be more than a record holds. Each
    /// of them is one character.
    private static func pieces(_ segment: Segment) -> [Segment] {
        guard segment.reading.count > maxReading else { return [segment] }
        let text = Array(String(decoding: segment.text, as: UTF8.self).unicodeScalars)
        func piece(_ reading: ArraySlice<UInt8>, _ text: [UInt8]) -> Segment {
            var piece = Segment(reading: Array(reading), text: text)
            piece.isDirect = segment.isDirect
            return piece
        }
        guard text.count == segment.reading.count else { return [piece(segment.reading[..<maxReading], segment.text)] }
        return stride(from: 0, to: text.count, by: maxReading).map { from in
            let range = from..<min(from + maxReading, text.count)
            return piece(segment.reading[range], text[range].flatMap { Array(String($0).utf8) })
        }
    }
}
