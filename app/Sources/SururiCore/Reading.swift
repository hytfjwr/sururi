/// Codes together with the width of each ASCII character among them.
struct Reading {
    let codes: [UInt8]
    /// Which of them are in English words.
    let english: [Bool]
    let full: [Bool]

    init(_ codes: [UInt8], english: [Bool], rule: WidthRule) {
        self.codes = codes
        self.english = english
        full = rule.full(codes, english: english)
    }

    init(_ units: some Sequence<Split.Unit>, rule: WidthRule) {
        var codes: [UInt8] = []
        var english: [Bool] = []
        for unit in units {
            codes += unit.codes
            for _ in unit.codes { english.append(unit.isEnglish) }
        }
        self.init(codes, english: english, rule: rule)
    }

    /// The reading of something that goes on from `start`. Behind it, a symbol between two letters or
    /// digits is taken for a part of a word.
    init(_ codes: [UInt8], after start: Reading, rule: WidthRule) {
        var english = codes.indices.map { i in
            codes[i] < 0x80 && i > 0 && i + 1 < codes.count && Ascii.isAlphanumeric(codes[i - 1])
                && Ascii.isAlphanumeric(codes[i + 1])
        }
        for (i, code) in start.codes.enumerated() {
            guard i < codes.count, Ascii.lower(codes[i]) == Ascii.lower(code) else { break }
            english[i] = start.english[i]
        }
        self.init(codes, english: english, rule: rule)
    }

    var count: Int { codes.count }
    var hasLetters: Bool { codes.contains(where: Ascii.isLetter) }

    /// Some of the codes as they are shown.
    func text(_ range: Range<Int>, katakana: Bool) -> String {
        var out = ""
        var from = range.lowerBound
        func kana(upTo end: Int) {
            if from == end { return }
            out += katakana ? Kana.katakana(codes[from..<end]) : Kana.hiragana(codes[from..<end])
        }
        for i in range where codes[i] < 0x80 {
            kana(upTo: i)
            out.unicodeScalars.append(full[i] ? Ascii.fullWidth(codes[i]) : Unicode.Scalar(codes[i]))
            from = i + 1
        }
        kana(upTo: range.upperBound)
        return out
    }

    func text(katakana: Bool) -> String { text(0..<count, katakana: katakana) }
}
