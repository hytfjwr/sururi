import CSururi

/// The one-byte codes that readings are made of. ASCII keeps its values; hiragana and a few
/// symbols are above it.
public enum Kana {
    private static let characters: [Unicode.Scalar?] = (0...255).map {
        let c = sururi_kana_char(UInt32($0))
        return c == 0 ? nil : Unicode.Scalar(c)
    }

    private static let codes: [Unicode.Scalar: UInt8] = {
        var codes: [Unicode.Scalar: UInt8] = [:]
        for (i, c) in characters.enumerated() { if let c { codes[c] = UInt8(i) } }
        return codes
    }()

    /// The code of ー.
    public static let long = code("ー")!

    public static func code(_ c: Unicode.Scalar) -> UInt8? { codes[c] }

    /// The codes of a text in hiragana, ASCII and the symbols that have a code, or nil.
    public static func encode(_ text: String) -> [UInt8]? {
        var out: [UInt8] = []
        for c in text.unicodeScalars {
            guard let code = codes[c] else { return nil }
            out.append(code)
        }
        return out
    }

    public static func hiragana(_ reading: some Sequence<UInt8>) -> String {
        var out = String.UnicodeScalarView()
        for k in reading { if let c = characters[Int(k)] { out.append(c) } }
        return String(out)
    }

    public static func katakana(_ reading: some Sequence<UInt8>) -> String {
        var out = String.UnicodeScalarView()
        for k in reading {
            guard let c = characters[Int(k)] else { continue }
            out.append(isHiragana(k) ? Unicode.Scalar(c.value + 0x60)! : c)
        }
        return String(out)
    }

    /// The full-width form of printable ASCII, as a Japanese keyboard writes it.
    public static func fullWidth(_ c: UInt8) -> Unicode.Scalar {
        switch c {
        case 0x20: "\u{3000}"
        case 0x22: "\u{201D}"
        case 0x27: "\u{2019}"
        case 0x60: "\u{2018}"
        case 0x7E: "\u{301C}"
        case 0x5C: "\u{FFE5}"
        case 0x21...0x7E: Unicode.Scalar(0xFF01 - 0x21 + UInt32(c)) ?? Unicode.Scalar(c)
        default: Unicode.Scalar(c)
        }
    }

    /// ぁ to ゖ.
    private static func isHiragana(_ code: UInt8) -> Bool {
        guard let c = characters[Int(code)] else { return false }
        return (0x3041...0x3096).contains(c.value)
    }
}
