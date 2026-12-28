/// Codes together with the width of each ASCII character among them.
struct Reading {
    let codes: [UInt8]
    let full: [Bool]

    init(_ codes: [UInt8], rule: WidthRule, literal: Bool) {
        self.codes = codes
        full = rule.full(codes, literal: literal)
    }

    var count: Int { codes.count }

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
