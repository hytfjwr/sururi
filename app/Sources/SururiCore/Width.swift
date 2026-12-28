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

    /// Which codes are written full width. A symbol of an English word is not, and neither is one
    /// beside a digit, as in 100% and 10:30.
    func full(_ codes: [UInt8], english: [Bool]) -> [Bool] {
        var full = codes.indices.map { i in
            let c = codes[i]
            if c >= 0x80 || c == 0x20 || Ascii.isLetter(c) || english[i] { return false }
            if Ascii.isDigit(c) { return digits == .full }
            let isJoined = (i > 0 && Ascii.isDigit(codes[i - 1])) || (i + 1 < codes.count && Ascii.isDigit(codes[i + 1]))
            return !isJoined && symbols == .full
        }
        if digits == .full { narrowNumbers(codes, &full) }
        if symbols == .full { matchBrackets(codes, &full) }
        return full
    }

    /// The digits of a number that touches a letter are half width, as in EC2 and 3D.
    private func narrowNumbers(_ codes: [UInt8], _ full: inout [Bool]) {
        var i = 0
        while i < codes.count {
            guard Ascii.isDigit(codes[i]) else { i += 1; continue }
            let from = i
            while i < codes.count, Ascii.isDigit(codes[i]) || (i + 1 < codes.count && Ascii.isMark(codes[i]) && Ascii.isDigit(codes[i + 1])) {
                i += 1
            }
            let isJoined = (from > 0 && Ascii.isLetter(codes[from - 1])) || (i < codes.count && Ascii.isLetter(codes[i]))
            if isJoined { for j in from..<i { full[j] = false } }
        }
    }

    /// Two brackets that belong together have the width of the first.
    private func matchBrackets(_ codes: [UInt8], _ full: inout [Bool]) {
        var open: [Int] = []
        for (i, c) in codes.enumerated() {
            switch c {
            case 0x28, 0x5B, 0x7B, 0x3C: open.append(i)
            case 0x29, 0x5D, 0x7D, 0x3E:
                guard let first = open.last, codes[first] == (c == 0x29 ? 0x28 : c - 2) else { continue }
                open.removeLast()
                full[i] = full[first]
            default: break
            }
        }
    }
}

enum Ascii {
    static func isDigit(_ c: UInt8) -> Bool { (0x30...0x39).contains(c) }
    static func isUpper(_ c: UInt8) -> Bool { (0x41...0x5A).contains(c) }
    static func isLetter(_ c: UInt8) -> Bool { isUpper(c) || (0x61...0x7A).contains(c) }
    static func isAlphanumeric(_ c: UInt8) -> Bool { isDigit(c) || isLetter(c) }
    /// Any other printable character than a space.
    static func isMark(_ c: UInt8) -> Bool { (0x21...0x7E).contains(c) && !isAlphanumeric(c) }
    /// The small letter of a capital, and everything else as it is.
    static func lower(_ c: UInt8) -> UInt8 { isUpper(c) ? c | 0x20 : c }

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
