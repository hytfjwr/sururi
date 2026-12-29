/// Gives the ASCII characters of candidates the width that they have in the reading. What the person
/// has used before or registered stays as it was.
enum Restyle {
    /// A candidate with its characters mapped. Heads and tails are mapped one by one, so that the
    /// lengths of the parts stay right.
    static func map(_ candidate: Candidate, _ table: [Unicode.Scalar: Unicode.Scalar]) -> Candidate {
        if table.isEmpty || candidate.isUsed || candidate.isRegistered { return candidate }
        func mapped(_ bytes: ArraySlice<UInt8>) -> [UInt8] {
            var out = String.UnicodeScalarView()
            for s in String(decoding: bytes, as: UTF8.self).unicodeScalars { out.append(table[s] ?? s) }
            return Array(String(out).utf8)
        }
        var result = candidate
        var text: [UInt8] = []
        var at = 0
        for (i, part) in candidate.parts.enumerated() {
            let head = mapped(candidate.text[at..<at + part.textHead])
            let tail = mapped(candidate.text[at + part.textHead..<at + part.text])
            text += head + tail
            result.parts[i].textHead = head.count
            result.parts[i].text = head.count + tail.count
            at += part.text
        }
        result.text = text
        return result
    }

    /// The digits and symbols that are full width everywhere in this part of the reading.
    static func widths(_ reading: Reading, _ range: Range<Int>) -> [Unicode.Scalar: Unicode.Scalar] {
        var table: [Unicode.Scalar: Unicode.Scalar] = [:]
        var half: Set<UInt8> = []
        for i in range where reading.codes[i] < 0x80 {
            let code = reading.codes[i]
            if reading.full[i] { table[Unicode.Scalar(code)] = Ascii.fullWidth(code) } else { half.insert(code) }
        }
        for code in half { table[Unicode.Scalar(code)] = nil }
        return table
    }

    /// Only the first one of each text. It counts as used or registered if one of them does.
    private static func unique(_ candidates: some Sequence<Candidate>) -> [Candidate] {
        var list: [Candidate] = []
        var places: [[UInt8]: Int] = [:]
        for candidate in candidates {
            if let place = places[candidate.text] {
                list[place].isUsed = list[place].isUsed || candidate.isUsed
                list[place].isRegistered = list[place].isRegistered || candidate.isRegistered
            } else {
                places[candidate.text] = list.count
                list.append(candidate)
            }
        }
        return list
    }

    /// Suggestions for an input, each in the widths of its own reading, without the duplicates this makes.
    static func suggestions(_ candidates: Candidates, for input: Reading, rule: WidthRule) -> [Candidate] {
        unique(candidates.lazy.map { candidate in
            let reading = Reading(candidate.reading, after: input, rule: rule)
            return map(candidate, widths(reading, 0..<reading.count))
        })
    }

    private static let printable: ClosedRange<UInt8> = 0x20...0x7E
    private static let toHalf = Dictionary(uniqueKeysWithValues: printable.map { (Ascii.fullWidth($0), Unicode.Scalar($0)) })
    private static let toFull = Dictionary(uniqueKeysWithValues: printable.map { (Unicode.Scalar($0), Ascii.fullWidth($0)) })

    /// The candidates of a phrase that has ASCII in its reading: in the widths of the reading,
    /// without the duplicates this makes, and with the first one in half and in full width.
    static func phrase(_ candidates: Candidates, _ reading: Reading, _ range: Range<Int>) -> [Candidate] {
        let table = widths(reading, range)
        var list = unique(candidates.lazy.map { map($0, table) })
        guard let first = list.first else { return list }
        var texts = Set(list.map(\.text))

        func plain(_ candidate: Candidate) -> Candidate {
            var candidate = candidate
            candidate.isUsed = false
            candidate.isRegistered = false
            return candidate
        }
        // The other width of a number is often wanted, and that of a word hardly ever.
        var place = reading.codes[range].allSatisfy { $0 < 0x80 && !Ascii.isLetter($0) } ? 1 : list.count
        for table in [toHalf, toFull] {
            let variant = map(plain(first), table)
            if !texts.insert(variant.text).inserted { continue }
            list.insert(variant, at: place)
            place += 1
        }
        return list
    }
}
