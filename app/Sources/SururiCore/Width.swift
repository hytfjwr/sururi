/// Whether the ASCII characters of a reading are written half or full width.
public struct WidthRule: Equatable, Sendable {
    public enum Width: Equatable, Sendable { case half, full }

    public var digits: Width
    /// Printable ASCII other than letters, digits and space.
    public var symbols: Width

    public init(digits: Width = .half, symbols: Width = .full) {
        self.digits = digits
        self.symbols = symbols
    }

    /// Which codes are written full width. A symbol beside a letter or digit belongs to it, as in
    /// 100% and 10:30, and so does every symbol of a literal input.
    func full(_ codes: [UInt8], literal: Bool) -> [Bool] {
        codes.indices.map { i in
            let c = codes[i]
            if c >= 0x80 || c == 0x20 || Ascii.isLetter(c) { return false }
            if Ascii.isDigit(c) { return digits == .full }
            let joined = (i > 0 && Ascii.isAlphanumeric(codes[i - 1]))
                || (i + 1 < codes.count && Ascii.isAlphanumeric(codes[i + 1]))
            return !literal && !joined && symbols == .full
        }
    }
}

enum Ascii {
    static func isDigit(_ c: UInt8) -> Bool { (0x30...0x39).contains(c) }
    static func isUpper(_ c: UInt8) -> Bool { (0x41...0x5A).contains(c) }
    static func isLetter(_ c: UInt8) -> Bool { isUpper(c) || (0x61...0x7A).contains(c) }
    static func isAlphanumeric(_ c: UInt8) -> Bool { isDigit(c) || isLetter(c) }

    /// The full-width form of printable ASCII, as a Japanese keyboard writes it.
    static func fullWidth(_ c: UInt8) -> Unicode.Scalar {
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

    static func fullWidth(_ keys: String) -> String {
        var out = String.UnicodeScalarView()
        for s in keys.unicodeScalars { out.append(s.isASCII ? fullWidth(UInt8(s.value)) : s) }
        return String(out)
    }
}
