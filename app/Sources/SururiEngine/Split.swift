import CSururi

/// Typed keys cut into what they stand for.
public struct Split: Equatable, Sendable {
    /// What some keys make together. Each character of an English word is one of its own.
    public struct Unit: Equatable, Sendable {
        /// How many keys.
        public var keys: Int
        public var codes: [UInt8]
        /// A character of an English word, or a mark that belongs to one.
        public var isEnglish = false
        /// The first character of an English word.
        public var isFirst = false
        /// Keys in front of the cursor that are not kana yet. The codes are the keys themselves.
        public var isWaiting = false
        /// The English word is in the dictionary, or has been written before.
        public var isKnown = false

        public init(
            keys: Int, codes: [UInt8], isEnglish: Bool = false, isFirst: Bool = false, isWaiting: Bool = false,
            isKnown: Bool = false
        ) {
            self.keys = keys
            self.codes = codes
            self.isEnglish = isEnglish
            self.isFirst = isFirst
            self.isWaiting = isWaiting
            self.isKnown = isKnown
        }
    }

    /// What is known about a key.
    public enum Use: UInt8, Sendable {
        case open = 0
        /// It stays the character it is.
        case letter = 1
        /// It stays a part of the kana that it makes.
        case kana = 2
    }

    public struct Options: OptionSet, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        /// Nothing more will be typed.
        public static let ended = Options(rawValue: 1)
        /// Look for English words. Otherwise only the keys that stay are letters.
        public static let english = Options(rawValue: 2)
        /// The keys are those of a phrase in kana, and wanted is the English word that they could be
        /// as well. There are no units if there is none.
        public static let other = Options(rawValue: 4)
    }

    /// The romaji state of the waiting keys.
    public var state: UInt8
    public var units: [Unit]
}

extension DictionaryFile {
    /// More keys than this are not split.
    public static let maxKeys = 600

    /// Tells kana and English words apart. `uses` has something for each key, and `before` is the right
    /// id of the word in front of the input. No kana is made of keys on both sides of `cursor`.
    public func split(
        _ keys: [UInt8], uses: [Split.Use], cursor: Int, options: Split.Options, before: UInt16 = 0, past: Past = .none,
        now: UInt32
    ) throws(EngineError) -> Split {
        var request: [UInt8] = []
        request.reserveCapacity(12 + keys.count * 2)
        request.appendU32(now)
        request.appendU16(Int(before))
        request.appendU16(keys.count)
        request.appendU16(cursor)
        request.append(options.rawValue)
        request.append(0)
        request += keys
        for use in uses { request.append(use.rawValue) }
        let out = try fill(4 + keys.count * 5) { buffer, size in
            past.main.pass { main, mainCount in
                past.recent.pass { recent, recentCount in
                    request.pass { sururi_split(start, count, main, mainCount, recent, recentCount, $0, $1, buffer, size) }
                }
            }
        }
        var split = Split(state: out[0], units: [])
        split.units.reserveCapacity(out.u16(2))
        var at = 4
        for _ in 0..<out.u16(2) {
            let flags = out[at + 1]
            let from = at + 3
            at = from + Int(out[at + 2])
            split.units.append(Split.Unit(
                keys: Int(out[from - 3]), codes: Array(out[from..<at]), isEnglish: flags & 1 != 0, isFirst: flags & 2 != 0,
                isWaiting: flags & 4 != 0, isKnown: flags & 8 != 0))
        }
        return split
    }
}
