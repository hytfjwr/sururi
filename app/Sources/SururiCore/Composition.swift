/// The text being typed: what has become codes, on both sides of a cursor, and the keys at the
/// cursor that are not kana yet. It remembers which keys made which codes.
struct Composition {
    /// Keys and the codes they became. The keys are empty when they are not known.
    struct Chunk {
        var keys: [UInt8]
        var codes: [UInt8]
    }

    private let dictionary: DictionaryFile
    private var before: [Chunk] = []
    /// What is behind the cursor, the nearest last.
    private var after: [Chunk] = []
    /// The keys that are not kana yet, and the romaji state they are in.
    private var waiting: [UInt8] = []
    private(set) var state: UInt8 = 0
    /// Every further key stands for itself.
    private(set) var isLiteral = false

    init(_ dictionary: DictionaryFile) { self.dictionary = dictionary }

    var isEmpty: Bool { before.isEmpty && after.isEmpty && waiting.isEmpty }
    var isAtEnd: Bool { after.isEmpty }

    /// The codes without the pending keys.
    var settledCodes: [UInt8] {
        var out: [UInt8] = []
        for chunk in before { out += chunk.codes }
        for chunk in after.reversed() { out += chunk.codes }
        return out
    }

    /// All codes, with the pending keys as they would be if no key followed.
    var codes: [UInt8] {
        var out: [UInt8] = []
        for chunk in before { out += chunk.codes }
        out += pendingCodes
        for chunk in after.reversed() { out += chunk.codes }
        return out
    }

    /// What the pending keys are when no key follows.
    private var pendingCodes: [UInt8] {
        if waiting.isEmpty { return [] }
        let codes = dictionary.flush(state)
        return codes.isEmpty ? waiting : codes
    }

    /// The keys that spell everything in front of the cursor, or nothing if some are not known.
    var typed: [UInt8] {
        var out: [UInt8] = []
        for chunk in before {
            if chunk.keys.isEmpty { return [] }
            out += chunk.keys
        }
        return out + waiting
    }

    /// The keys behind some of the codes. A code whose key is not known stands for itself.
    /// Pending keys must have been flushed.
    func keys(in range: Range<Int>) -> String {
        var out: [UInt8] = []
        var start = 0
        for chunk in before + after.reversed() {
            let end = start + chunk.codes.count
            let shared = range.clamped(to: start..<end)
            if shared == start..<end, !chunk.keys.isEmpty {
                out += chunk.keys
            } else {
                for i in shared {
                    let code = chunk.codes[i - start]
                    let spelled = dictionary.spelling(code)
                    out += spelled.isEmpty ? Array(Kana.hiragana([code]).utf8) : spelled
                }
            }
            start = end
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// The text as it is shown, and where the cursor is in it, in UTF-16 units. Pending keys are
    /// full width, so that the text does not jump when they become kana.
    func display(_ rule: WidthRule, katakana: Bool) -> (text: String, cursor: Int) {
        let reading = Reading(settledCodes, rule: rule, literal: isLiteral)
        let split = before.reduce(0) { $0 + $1.codes.count }
        var text = reading.text(0..<split, katakana: katakana)
        text += Ascii.fullWidth(String(decoding: waiting, as: UTF8.self))
        let cursor = text.utf16.count
        text += reading.text(split..<reading.count, katakana: katakana)
        return (text, cursor)
    }

    // MARK: Editing

    /// Types a printable ASCII key at the cursor.
    mutating func insert(_ key: UInt8) {
        if waiting.isEmpty {
            settle()
            if Ascii.isDigit(key) { joinNumber() }
        }
        if Ascii.isUpper(key), !isLiteral {
            flush()
            isLiteral = true
        }
        if isLiteral {
            before.append(Chunk(keys: [key], codes: [key]))
        } else {
            feed(key)
        }
    }

    /// Makes codes of the pending keys.
    mutating func flush() {
        if waiting.isEmpty { return }
        before.append(Chunk(keys: waiting, codes: pendingCodes))
        waiting = []
        state = 0
    }

    mutating func backspace() {
        if !waiting.isEmpty {
            let rest = waiting.dropLast()
            waiting = []
            state = 0
            for key in rest { feed(key) }
        } else if var chunk = before.popLast() {
            chunk.codes.removeLast()
            if !chunk.codes.isEmpty { before.append(spelled(chunk.codes)) }
        }
        if waiting.isEmpty { settle() }
    }

    mutating func delete() {
        flush()
        if var chunk = after.popLast() {
            chunk.codes.removeFirst()
            if !chunk.codes.isEmpty { after.append(spelled(chunk.codes)) }
        }
        settle()
    }

    mutating func moveLeft() {
        flush()
        guard let chunk = before.popLast() else { return }
        if chunk.codes.count == 1 {
            after.append(chunk)
        } else {
            before.append(spelled(chunk.codes.dropLast()))
            after.append(spelled(chunk.codes.suffix(1)))
        }
    }

    mutating func moveRight() {
        flush()
        guard let chunk = after.popLast() else { return }
        if chunk.codes.count == 1 {
            before.append(chunk)
        } else {
            before.append(spelled(chunk.codes.prefix(1)))
            after.append(spelled(chunk.codes.dropFirst()))
        }
    }

    mutating func moveToStart() {
        flush()
        after += before.reversed()
        before = []
    }

    mutating func moveToEnd() {
        flush()
        before += after.reversed()
        after = []
    }

    // MARK: Chunks

    /// Sends a key through the romaji table. The keys that are not pending afterwards made the
    /// codes that came out.
    private mutating func feed(_ key: UInt8) {
        let step = dictionary.step(state, key)
        state = step.state
        waiting.append(key)
        if step.codes.isEmpty { return }
        let used = max(0, waiting.count - dictionary.pending(state).count)
        before.append(Chunk(keys: Array(waiting.prefix(used)), codes: step.codes))
        waiting.removeFirst(used)
    }

    /// A chunk for codes whose keys have to be made up.
    private func spelled(_ codes: some Sequence<UInt8>) -> Chunk {
        let codes = Array(codes)
        var keys: [UInt8] = []
        for code in codes {
            let spelling = dictionary.spelling(code)
            if spelling.isEmpty { return Chunk(keys: [], codes: codes) }
            keys += spelling
        }
        return Chunk(keys: keys, codes: codes)
    }

    /// Rewrites the keys in front of the cursor if they only made their codes thanks to what
    /// followed them, like the n of nka.
    private mutating func settle() {
        guard let chunk = before.last else { return }
        var state: UInt8 = 0
        var codes: [UInt8] = []
        for key in chunk.keys {
            let step = dictionary.step(state, key)
            state = step.state
            codes += step.codes
        }
        if state != 0 || codes != chunk.codes { before[before.count - 1] = spelled(chunk.codes) }
    }

    /// The - , . between two digits are meant as they are, not as ー 、 。.
    private mutating func joinNumber() {
        let count = before.count
        guard count >= 2, let previous = before[count - 2].codes.last, Ascii.isDigit(previous) else { return }
        let chunk = before[count - 1]
        guard chunk.keys.count == 1, chunk.codes.count == 1 else { return }
        let symbol: Unicode.Scalar
        switch chunk.keys[0] {
        case UInt8(ascii: "-"): symbol = "ー"
        case UInt8(ascii: ","): symbol = "、"
        case UInt8(ascii: "."): symbol = "。"
        default: return
        }
        if chunk.codes[0] == Kana.code(symbol) { before[count - 1].codes = chunk.keys }
    }
}
