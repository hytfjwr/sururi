/// A way of writing that F6 to F10 give a phrase. It is not one of the candidates.
enum Form: Equatable {
    enum Letters: Equatable {
        case typed, upper, capitalized

        var next: Letters {
            switch self {
            case .typed: .upper
            case .upper: .capitalized
            case .capitalized: .typed
            }
        }

        func apply(_ keys: String) -> String {
            switch self {
            case .typed: keys
            case .upper: keys.uppercased()
            case .capitalized: keys.prefix(1).uppercased() + keys.dropFirst().lowercased()
            }
        }
    }

    case hiragana, katakana, halfKatakana
    case fullKeys(Letters)
    case halfKeys(Letters)

    /// The form that a function key gives a phrase that has `previous`.
    static func pressed(_ number: Int, previous: Form?) -> Form? {
        switch number {
        case 6: return .hiragana
        case 7: return .katakana
        case 8: return .halfKatakana
        case 9:
            if case .fullKeys(let letters) = previous { return .fullKeys(letters.next) }
            return .fullKeys(.typed)
        case 10:
            if case .halfKeys(let letters) = previous { return .halfKeys(letters.next) }
            return .halfKeys(.typed)
        default: return nil
        }
    }

    /// A phrase in this form. `kana` is its reading without English words, and `keys` are the keys that
    /// typed it.
    func candidate(kana: () -> Reading, keys: () -> [UInt8]) -> Candidate {
        func written(_ letters: Letters, _ width: (String) -> String) -> Candidate {
            let keys = keys()
            return .plain(keys, width(letters.apply(String(decoding: keys, as: UTF8.self))))
        }
        let reading: Reading
        switch self {
        case .fullKeys(let letters): return written(letters, Ascii.fullWidth)
        case .halfKeys(let letters): return written(letters) { $0 }
        case .hiragana, .katakana, .halfKatakana: reading = kana()
        }
        if case .halfKatakana = self { return .plain(reading.codes, HalfKatakana.text(reading.codes)) }
        return .plain(reading.codes, reading.text(katakana: self == .katakana))
    }
}
