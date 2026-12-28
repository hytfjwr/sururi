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

    /// Some of a reading in this form. `keys` are the keys that typed it.
    func text(_ reading: Reading, _ range: Range<Int>, keys: () -> String) -> String {
        switch self {
        case .hiragana: reading.text(range, katakana: false)
        case .katakana: reading.text(range, katakana: true)
        case .halfKatakana: HalfKatakana.text(reading.codes[range])
        case .fullKeys(let letters): Ascii.fullWidth(letters.apply(keys()))
        case .halfKeys(let letters): letters.apply(keys())
        }
    }
}
