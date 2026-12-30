import CSururi

/// What is known of the person: what they have written before, all but the newest records and the
/// newest, and what they have registered.
public struct Past: Sendable {
    public var main: HistoryIndex
    public var recent: HistoryIndex
    public var user: UserTable
    /// How often records have been taken away so far. What was found before may be gone since.
    public var removals: Int
    public static let none = Past(main: .empty, recent: .empty)

    public init(main: HistoryIndex, recent: HistoryIndex, user: UserTable = .empty, removals: Int = 0) {
        self.main = main
        self.recent = recent
        self.user = user
        self.removals = removals
    }

    /// The addresses and lengths of all three, as the engine takes them.
    func pass<R>(
        _ body: (UnsafePointer<UInt8>?, Int, UnsafePointer<UInt8>?, Int, UnsafePointer<UInt8>?, Int) -> R
    ) -> R {
        user.pass { user, userCount in
            main.pass { main, mainCount in
                recent.pass { recent, recentCount in body(user, userCount, main, mainCount, recent, recentCount) }
            }
        }
    }
}

/// The text in front of the input.
public struct Front: Equatable, Sendable {
    /// The last phrase that was committed: its reading and text.
    public var reading: [UInt8]
    public var text: [UInt8]
    /// The right id of its last word, or 0.
    public var rightID: UInt16
    public static let none = Front(reading: [], text: [], rightID: 0)

    public init(reading: [UInt8], text: [UInt8], rightID: UInt16) {
        self.reading = reading
        self.text = text
        self.rightID = rightID
    }
}

/// One way to write a phrase, or a suggestion of one or more phrases.
public struct Candidate: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        /// Lengths in codes and in bytes. The head is the phrase without its trailing particles.
        public var reading: Int
        public var readingHead: Int
        public var text: Int
        public var textHead: Int

        public init(reading: Int, readingHead: Int, text: Int, textHead: Int) {
            self.reading = reading
            self.readingHead = readingHead
            self.text = text
            self.textHead = textHead
        }
    }

    /// The input had a mistake that this candidate corrects.
    public var isCorrection: Bool
    /// The person has used it before.
    public var isUsed: Bool
    /// It is in the user dictionary, or has a word of it.
    public var isRegistered: Bool
    /// It is no part of a sentence. See `UserWord.Kind.text`.
    public var standsAlone: Bool
    public var rightID: UInt16
    public var parts: [Part]
    public var reading: [UInt8]
    public var text: [UInt8]

    public var string: String { String(decoding: text, as: UTF8.self) }

    public init(
        isCorrection: Bool = false, isUsed: Bool = false, isRegistered: Bool = false, standsAlone: Bool = false,
        rightID: UInt16, parts: [Part], reading: [UInt8], text: [UInt8]
    ) {
        self.isCorrection = isCorrection
        self.isUsed = isUsed
        self.isRegistered = isRegistered
        self.standsAlone = standsAlone
        self.rightID = rightID
        self.parts = parts
        self.reading = reading
        self.text = text
    }
}

/// Candidates as the engine wrote them. Each is read only when it is asked for.
public struct Candidates: RandomAccessCollection, Sendable {
    private let bytes: [UInt8]
    private var starts: [Int]

    init(_ bytes: [UInt8], from: Int, count: Int) {
        self.bytes = bytes
        var starts: [Int] = []
        starts.reserveCapacity(count)
        var at = from
        for _ in 0..<count {
            starts.append(at)
            at += bytes.u16(at)
        }
        self.starts = starts
    }

    public var startIndex: Int { 0 }
    public var endIndex: Int { starts.count }

    /// Whether one of them has this text, without reading them.
    public func contains(text: [UInt8]) -> Bool { starts.contains { self.text(at: $0).elementsEqual(text) } }

    /// Takes away those with something that the person has used before, but not registered, if `isUnwanted` says so of
    /// its text.
    public mutating func removeUsed(where isUnwanted: (ArraySlice<UInt8>) -> Bool) {
        starts = starts.filter { bytes[$0 + 2] & 6 != 2 || !isUnwanted(text(at: $0).dropFirst(bytes.u16($0 + 6))) }
    }

    private func text(at start: Int) -> ArraySlice<UInt8> {
        var from = start + 8 + Int(bytes[start + 3]) * 6
        var count = 0
        for p in stride(from: start + 8, to: from, by: 6) {
            from += Int(bytes[p])
            count += bytes.u16(p + 2)
        }
        return bytes[from..<from + count]
    }

    public subscript(i: Int) -> Candidate {
        let at = starts[i]
        let count = Int(bytes[at + 3])
        var parts: [Candidate.Part] = []
        var reading = 0
        var text = 0
        for p in stride(from: at + 8, to: at + 8 + count * 6, by: 6) {
            parts.append(.init(
                reading: Int(bytes[p]), readingHead: Int(bytes[p + 1]), text: bytes.u16(p + 2), textHead: bytes.u16(p + 4)))
            reading += Int(bytes[p])
            text += bytes.u16(p + 2)
        }
        let from = at + 8 + count * 6
        let flags = bytes[at + 2]
        return Candidate(
            isCorrection: flags & 1 != 0, isUsed: flags & 2 != 0, isRegistered: flags & 4 != 0, standsAlone: flags & 8 != 0,
            rightID: UInt16(bytes.u16(at + 4)), parts: parts, reading: Array(bytes[from..<from + reading]),
            text: Array(bytes[from + reading..<from + reading + text]))
    }
}

/// A phrase of a conversion: where it is in the reading, and how it can be written.
public struct Phrase: Sendable {
    public var start: Int
    public var length: Int
    public var candidates: Candidates
}

extension DictionaryFile {
    /// The longest reading that can be converted.
    public static let maxReading = 250

    /// Cuts a reading into phrases and lists the ways to write each. `fixed` holds the lengths of
    /// the first phrases if the person has set them. `now` is in seconds since 1970.
    public func convert(
        _ reading: [UInt8], fixed: [Int] = [], front: Front = .none, past: Past = .none, now: UInt32, limit: Int = 200
    ) throws(EngineError) -> [Phrase] {
        let request = Self.request(reading, 0, [], [], fixed, front, now, limit)
        let out = try fill(1 << 16) { buffer, size in
            past.pass { user, userCount, main, mainCount, recent, recentCount in
                request.pass {
                    sururi_convert(
                        start, count, user, userCount, main, mainCount, recent, recentCount, $0, $1, buffer, size)
                }
            }
        }
        var phrases: [Phrase] = []
        var at = 4
        for _ in 0..<out.u32(0) {
            let candidates = Candidates(out, from: at + 12, count: Int(out.u32(at + 4)))
            phrases.append(Phrase(start: out.u16(at), length: out.u16(at + 2), candidates: candidates))
            at += 12 + Int(out.u32(at + 8))
        }
        return phrases
    }

    /// Suggests what the person may be about to write. `reading` is what has become kana and English
    /// words, and `state` the romaji state behind it. `typed` holds the keys that spell all of it, or
    /// nothing if they are not known, and `spans` how many of them made each code, where codes that
    /// came out together count as the first one.
    public func predict(
        _ reading: [UInt8], state: UInt8, typed: [UInt8], spans: [UInt8], front: Front = .none, past: Past = .none,
        now: UInt32, limit: Int = 9
    ) throws(EngineError) -> Candidates {
        let request = Self.request(reading, state, typed, spans, [], front, now, limit)
        let out = try fill(1 << 14) { buffer, size in
            past.pass { user, userCount, main, mainCount, recent, recentCount in
                request.pass {
                    sururi_predict(
                        start, count, user, userCount, main, mainCount, recent, recentCount, $0, $1, buffer, size)
                }
            }
        }
        return Candidates(out, from: 4, count: Int(out.u32(0)))
    }

    /// The request as `api.convert` in the engine reads it. What does not fit into it is left out,
    /// apart from the reading, which the engine refuses.
    private static func request(
        _ reading: [UInt8], _ state: UInt8, _ typed: [UInt8], _ spans: [UInt8], _ fixed: [Int], _ front: Front,
        _ now: UInt32, _ limit: Int
    ) -> [UInt8] {
        let typed = typed.count <= 255 && spans.count == reading.count ? typed : []
        let spans = typed.isEmpty ? [] : spans
        let front = front.reading.count <= 255 && front.text.count <= 0xFFFF ? front : .none
        var r: [UInt8] = []
        r.reserveCapacity(18 + reading.count * 2 + typed.count + fixed.count + front.reading.count + front.text.count)
        r.appendU32(now)
        r.appendU32(UInt32(limit))
        r.appendU16(Int(front.rightID))
        r.append(state)
        r.append(UInt8(truncatingIfNeeded: reading.count))
        r.append(UInt8(typed.count))
        r.append(UInt8(truncatingIfNeeded: fixed.count))
        r.append(UInt8(front.reading.count))
        r.append(0)
        r.appendU16(front.text.count)
        r += reading
        r += typed
        r += spans
        for length in fixed { r.append(UInt8(truncatingIfNeeded: length)) }
        r += front.reading
        r += front.text
        return r
    }
}
