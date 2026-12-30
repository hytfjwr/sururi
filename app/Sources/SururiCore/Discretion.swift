/// Tells what may be a password, a code or the number of a card from what is worth remembering. Such a text needs no
/// conversion, so little is lost if one too many is left out, and it must not come up while others look on.
enum Discretion {
    enum Verdict {
        /// Nothing speaks against remembering it.
        case plain
        /// A number by itself, or something with a number or a symbol in it that a password would have. In a sentence
        /// it is a part of that.
        case doubtful
        /// Not even in a sentence.
        case secret
    }

    static func judge(_ text: some Collection<UInt8>) -> Verdict {
        var digits = 0
        return judge(text, behind: &digits)
    }

    /// `digits` is how many digits are right in front of the text, and then how many are at its end. The number of a
    /// card is often typed in groups.
    static func judge(_ text: some Collection<UInt8>, behind digits: inout Int) -> Verdict {
        let codes = String(decoding: text, as: UTF8.self).unicodeScalars.map(code)
        let words = codes.split { $0 >= kana || $0 == 0x20 }
        let hasLongNumber = hasLongNumber(codes, words, behind: digits)
        let end = codes.reversed().prefix(while: isInNumber)
        digits = (end.count == codes.count ? digits : 0) + end.count(where: Ascii.isDigit)
        if hasLongNumber || words.contains(where: isSecret) { return .secret }
        if codes.contains(other) { return .plain }
        guard codes.contains(kana) else { return words.allSatisfy(isPlain) ? .plain : .doubtful }
        // Nobody has converted this. It may be a password whose letters have become kana: a name with a number at the
        // end or a long one in front, or a mix.
        let isPassword = words.contains { word in
            let digits = word.count(where: Ascii.isDigit)
            if digits == 0 || isPlain(word) { return false }
            return word.endIndex == codes.endIndex || (word.startIndex == 0 && digits >= 4) || turns(word) > 1
        }
        return isPassword ? .doubtful : .plain
    }

    /// Hiragana, and the few signs that letters make too.
    private static let kana: UInt8 = 0x80
    /// Kanji, katakana and all else that somebody has chosen.
    private static let other: UInt8 = 0x81

    /// The key of a character, whatever its width. In Japanese some keys write other marks.
    private static func code(_ scalar: Unicode.Scalar) -> UInt8 {
        switch scalar {
        case "\u{20}"..."\u{7E}": UInt8(scalar.value)
        case "\u{FF01}"..."\u{FF5E}": UInt8(scalar.value - 0xFEE0)
        case "\u{3041}"..."\u{3096}", "←", "↑", "→", "↓", "…", "『", "』": kana
        case "\u{3000}", "\t", "\n": 0x20
        case "。": 0x2E
        case "、": 0x2C
        case "・": 0x2F
        case "「": 0x5B
        case "」": 0x5D
        case "ー": 0x2D
        case "〜": 0x7E
        case "￥": 0x5C
        case "’": 0x27
        case "‘": 0x60
        case "”": 0x22
        default: other
        }
    }

    /// How often it goes from letters to digits or back.
    private static func turns(_ word: ArraySlice<UInt8>) -> Int {
        let both = word.filter(Ascii.isAlphanumeric)
        return zip(both, both.dropFirst()).count { Ascii.isDigit($0) != Ascii.isDigit($1) }
    }

    /// Digits, and what stands between groups of them.
    private static func isInNumber(_ code: UInt8) -> Bool { Ascii.isDigit(code) || code == 0x2D || code == 0x20 }

    /// Whether there is the number of a card or of a person. The address of a page or a file may have one as well.
    private static func hasLongNumber(_ codes: [UInt8], _ words: [ArraySlice<UInt8>], behind digits: Int) -> Bool {
        codes.split { !isInNumber($0) }.contains { number in
            let count = number.count(where: Ascii.isDigit)
            guard count > 0, count + (number.startIndex == 0 ? digits : 0) >= 12 else { return false }
            return !words.contains { $0.indices.overlaps(number.indices) && $0.contains(where: Ascii.isLetter) && isAddress($0) }
        }
    }

    /// A random mix of letters and digits, or an address with a password in it.
    private static func isSecret(_ word: ArraySlice<UInt8>) -> Bool {
        if word.split(whereSeparator: Ascii.isMark).contains(where: { $0.count >= 8 && turns($0) >= 4 }) { return true }
        guard let host = word.firstRange(of: Array("://".utf8))?.upperBound,
              let at = word[host...].prefix(while: { $0 != 0x2F }).lastIndex(of: 0x40) else { return false }
        return word[host..<at].contains(0x3A)
    }

    /// A word that is no number and has nothing in it that a password would have.
    private static func isPlain(_ word: ArraySlice<UInt8>) -> Bool {
        let hasDigit = word.contains(where: Ascii.isDigit)
        if !word.contains(where: Ascii.isLetter) { return !hasDigit }
        // Something like EC2 is too short for a password.
        if (word.count <= 5 && turns(word) <= 2) || isAddress(word) { return true }
        // A mark at an end belongs to a sentence, and some join words.
        return !hasDigit && !zip(word, zip(word.dropFirst(), word.dropFirst(2))).contains { before, next in
            Ascii.isLetter(before) && Ascii.isMark(next.0) && !joints.contains(next.0) && Ascii.isLetter(next.1)
        }
    }

    private static let joints = Set(".,:/_-'~".utf8)

    /// Of a page, a person or a file.
    private static func isAddress(_ word: ArraySlice<UInt8>) -> Bool {
        if word.firstRange(of: Array("://".utf8)) != nil { return true }
        let parts = word.split(separator: 0x2F)
        guard word.allSatisfy({ !Ascii.isMark($0) || signs.contains($0) }), parts.allSatisfy({ turns($0) <= 2 }) else { return false }
        if parts.count > 1 || word.first == 0x2F { return true }
        guard let dot = word.lastIndex(of: 0x2E), word[..<dot].contains(where: Ascii.isLetter) else { return false }
        let end = word[(dot + 1)...].prefix { $0 != 0x3A }
        return (2...5).contains(end.count) && end.allSatisfy { Ascii.isLetter($0) && !Ascii.isUpper($0) }
    }

    private static let signs = Set("./:_-~@+".utf8)
}
