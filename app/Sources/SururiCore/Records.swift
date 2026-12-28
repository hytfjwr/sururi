/// A phrase of a commit, as a record of the history holds it. The head is the phrase without its
/// trailing particles.
struct Segment {
    var reading: [UInt8]
    var text: [UInt8]
    var readingHead: Int
    var textHead: Int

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
    private static let maxSegments = 64
    private static let maxReading = 255

    /// The records of one commit, or nothing if it cannot be kept.
    static func rows(_ segments: [Segment], time: UInt32, flags: UInt8) -> [UInt8] {
        let readings = segments.reduce(0) { $0 + $1.reading.count }
        guard readings >= 1, readings <= maxReading, segments.allSatisfy({ !$0.reading.isEmpty && !$0.text.isEmpty })
        else { return [] }
        var rows: [UInt8] = []
        for from in stride(from: 0, to: segments.count, by: maxSegments) {
            let some = segments[from..<min(from + maxSegments, segments.count)]
            let length = some.reduce(8) { $0 + 6 + $1.reading.count + $1.text.count }
            guard length <= 0xFFFF else { return [] }
            rows.appendU16(length)
            rows.append(from == 0 ? flags : flags | continues)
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
        }
        return rows
    }
}
