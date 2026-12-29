/// The text being typed. It keeps the keys, and what the engine reads in them: kana, English words,
/// and keys at the cursor that are not kana yet.
struct Composition {
    /// What the keys mean besides themselves depends on this.
    struct Context {
        var past = Past.none
        /// The right id of the word in front of the input.
        var before: UInt16 = 0
        var now: UInt32 = 0
        /// Look for English words. Otherwise a capital makes a letter of every key from there on.
        var findsEnglish = true
    }

    private struct Key {
        var typed: UInt8
        /// The letter that this key is, whatever stands around it.
        var kept: UInt8?
        /// The word of the letter is cut, so that typing goes on with it and not behind it.
        var isCut = false
        /// The key stays a part of the kana that it makes.
        var isKana = false
        /// It spells a kana that is shown, and is not what the person has typed. It makes no word.
        var isSpelled = false
        /// What the person has typed for the kana that begins with this key, if that is known and
        /// something else. The other keys of the kana have nothing then.
        var source: [UInt8]?

        var use: Split.Use { kept != nil ? .letter : isKana || isSpelled ? .kana : .open }
        var original: [UInt8] { source ?? [typed] }
    }

    private let dictionary: DictionaryFile
    var context: Context
    /// The text in front ends in an English word, so that another one needs a space.
    var followsWord = false
    private var keys: [Key] = []
    private var units: [Split.Unit] = []
    /// How many units are in front of the cursor. Waiting keys are right in front of it.
    private var cursor = 0
    /// How many codes of the next unit are in front of the cursor too: it can be in the middle of きゃ.
    private var inside = 0
    /// The romaji state of the waiting keys.
    private(set) var state: UInt8 = 0

    init(_ dictionary: DictionaryFile, _ context: Context = Context()) {
        self.dictionary = dictionary
        self.context = context
    }

    var isEmpty: Bool { keys.isEmpty }
    var isAtEnd: Bool { cursor == units.count }
    /// Much more could not be read or converted. Waiting keys may become kana first.
    var isFull: Bool { isWaiting ? keys.count >= DictionaryFile.maxKeys - 2 : !hasRoom(10) }

    /// Whether some more keys, and as many codes, can be read and converted.
    func hasRoom(_ count: Int) -> Bool {
        keys.count < DictionaryFile.maxKeys - count
            && units.reduce(0) { $0 + $1.codes.count } < DictionaryFile.maxReading - count
    }

    private var isWaiting: Bool { cursor > 0 && units[cursor - 1].isWaiting }
    /// There is a capital in front of the cursor, and it makes letters of all keys behind it.
    private var isLiteral: Bool {
        !context.findsEnglish && keys[..<place].contains { $0.kept.map(Ascii.isUpper) ?? false }
    }
    /// The waiting keys seem to go on with the word in front of them.
    private var waitsBehindWord: Bool {
        guard isWaiting, cursor > 1, units[cursor - 2].isEnglish, let last = units[cursor - 2].codes.last else { return false }
        return Ascii.isLetter(last)
    }

    /// There are letters that did not become kana, more than the one that a slip leaves.
    var hasWord: Bool { units.count { $0.isEnglish && $0.codes.allSatisfy(Ascii.isLetter) } > 1 }

    /// Some of it is a word in letters, or taken as one.
    var hasEnglish: Bool { units.contains(where: \.isEnglish) }

    /// The codes without the waiting keys.
    var settledCodes: [UInt8] { units.flatMap { $0.isWaiting ? [] : $0.codes } }

    /// The keys that spell everything, and how many of them made each of `settledCodes`, where codes
    /// that came out together count as the first one.
    var typed: (keys: [UInt8], spans: [UInt8]) {
        var spans: [UInt8] = []
        for unit in units where !unit.isWaiting {
            for i in unit.codes.indices { spans.append(i == 0 ? UInt8(unit.keys) : 0) }
        }
        return (keys.map { $0.kept ?? $0.typed }, spans)
    }

    /// All codes, with the waiting keys as they are when no key follows.
    func reading(_ rule: WidthRule) -> Reading {
        Reading(units.flatMap { $0.isWaiting ? flushed($0) : [$0] }, rule: rule)
    }

    /// The space between two English words, when the first one is in front of this text and it begins
    /// with the other.
    func lead(_ text: some Collection<UInt8>) -> String {
        guard followsWord, let first = text.first else { return "" }
        return Ascii.isAlphanumeric(first) || (Ascii.isMark(first) && units.first?.isEnglish == true) ? " " : ""
    }

    /// The keys as they were typed.
    var allKeys: [UInt8] { keys.flatMap(\.original) }

    /// The keys that the person has typed for some of the codes. Waiting keys must have been finished.
    func keys(in range: Range<Int>) -> [UInt8] { keys(in: range, \.original) }

    private func keys(in range: Range<Int>, _ spelling: (Key) -> [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var code = 0
        var key = 0
        for unit in units {
            let codes = code..<code + unit.codes.count
            let shared = range.clamped(to: codes)
            if shared == codes {
                out += keys[key..<key + unit.keys].flatMap(spelling)
            } else {
                for i in shared { out += dictionary.spelling(unit.codes[i - code]) }
            }
            code = codes.upperBound
            key += unit.keys
        }
        return out
    }

    /// The text as it is shown, and where the cursor is in it, in UTF-16 units. Waiting keys are
    /// full width where kana will be, so that the text does not jump. Behind a word they are letters.
    func display(_ rule: WidthRule, katakana: Bool, waiting: WidthRule.Width = .full) -> (text: String, cursor: Int) {
        let settled = Reading(units.filter { !$0.isWaiting }, rule: rule)
        let split = units[..<cursor].reduce(inside) { $0 + ($1.isWaiting ? 0 : $1.codes.count) }
        var text = settled.text(0..<split, katakana: katakana)
        if isWaiting {
            let keys = String(decoding: units[cursor - 1].codes, as: UTF8.self)
            text += waiting == .full && !waitsBehindWord ? Ascii.fullWidth(keys) : keys
        }
        let end = text.utf16.count
        text += settled.text(split..<settled.count, katakana: katakana)
        let lead = lead(text.utf8)
        return (lead + text, lead.utf16.count + end)
    }

    // MARK: The other language

    /// Some of the codes as kana, with the letters that make none.
    func kana(in range: Range<Int>) -> [Split.Unit]? { read(range, []) }

    /// All of the codes as kana, as they are when no key follows.
    var kana: [UInt8] { read(keys.map(\.typed), [])?.flatMap(\.codes) ?? [] }

    /// What the keys of a phrase are in the other language: the kana that an English word could be, or
    /// the English word that kana could be. Nil if there is nothing like that.
    func other(_ range: Range<Int>, before: UInt16) -> [Split.Unit]? {
        guard context.findsEnglish else { return nil }
        var code = 0
        var isEnglish = false
        for unit in units {
            if range.contains(code), unit.isEnglish { isEnglish = true }
            code += unit.codes.count
        }
        guard let units = read(range, isEnglish ? [] : [.english, .other], before: before) else { return nil }
        return isEnglish && units.contains { $0.isEnglish } ? nil : units
    }

    private func read(_ range: Range<Int>, _ options: Split.Options, before: UInt16 = 0) -> [Split.Unit]? {
        // A word is what has been typed. Kana need the keys that make them without their neighbours.
        read(options.contains(.english) ? keys(in: range) : keys(in: range) { [$0.typed] }, options, before: before)
    }

    private func read(_ keys: [UInt8], _ options: Split.Options, before: UInt16 = 0) -> [Split.Unit]? {
        let units = try? dictionary.split(
            keys, uses: Array(repeating: .open, count: keys.count), cursor: keys.count, options: options.union(.ended),
            before: before, past: context.past, now: context.now
        ).units
        return units?.isEmpty == false ? units : nil
    }

    // MARK: Editing
    //
    // What is shown changes only by typing, and only in front of the cursor. Taking away a character
    // leaves the others as they are, and so does moving the cursor. Only the width of a mark goes with
    // what stands beside it: あ:30 without its 30 is あ：.

    /// Types a printable ASCII key at the cursor. False means that there is no room for it.
    @discardableResult
    mutating func insert(_ key: UInt8) -> Bool {
        divide()
        let isLetter = isLiteral || (!context.findsEnglish && Ascii.isUpper(key))
        if isLetter { flush() }
        if !isWaiting { settle(inFrontOfLetter: isLetter) }
        guard keys.count < DictionaryFile.maxKeys else { return false }
        let place = place
        if !isLetter { release(place) }
        keys.insert(Key(typed: key, kept: isLetter ? key : nil), at: place)
        read(cursor: place + 1)
        return true
    }

    /// Nothing more will be typed: reads everything once more.
    mutating func finish() {
        if isWaiting { return read(cursor: place, options: .ended) }
        respell()
        read(cursor: keys.count, options: .ended)
    }

    /// Nothing more will be typed, and there is no conversion. What is shown stays, but a known word that
    /// is in letters only in part becomes whole: keys that wait at the end of about leave it as あぼうｔ.
    mutating func completeWords() {
        guard context.findsEnglish, inside == 0 else { return }
        func starts(_ units: [Split.Unit]) -> [Int] { units.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1.keys) } }
        let place = place
        var ended = self
        ended.read(cursor: place, options: .ended)
        let new = ended.units
        let newStarts = starts(new)
        let oldStarts = starts(units)
        // An n that waits is ん, and leaves no letter.
        let left = dictionary.flush(state)
        let leavesLetter = waitsBehindWord || left.isEmpty || left.contains { $0 < 0x80 }
        var end = new.count
        while end > 0 {
            var first = end - 1
            if new[first].isEnglish { while first > 0, !new[first].isFirst, new[first - 1].isEnglish { first -= 1 } }
            if new[first].isKnown, let from = oldStarts.firstIndex(of: newStarts[first]),
               let to = oldStarts.firstIndex(of: newStarts[end])
            {
                let isLetter = units[from..<to].map { $0.isEnglish || ($0.isWaiting && leavesLetter) }
                if isLetter.contains(true) && isLetter.contains(false) { units.replaceSubrange(from..<to, with: new[first..<end]) }
            }
            end = first
        }
        cursor = starts(units).firstIndex(of: place) ?? units.count
        if !isWaiting { state = 0 }
    }

    mutating func backspace() {
        divide()
        guard cursor > 0 else { return }
        keepWords()
        let unit = units[cursor - 1]
        if unit.isWaiting { return takeWaiting() }
        if unit.isEnglish { cutWord(cursor - 1) }
        replace(cursor - 1, with: unit.codes.dropLast())
        settle()
    }

    /// Takes away the last of the waiting keys.
    private mutating func takeWaiting() {
        keys.remove(at: place - 1)
        units[cursor - 1].keys -= 1
        units[cursor - 1].codes.removeLast()
        state = units[cursor - 1].codes.reduce(0) { dictionary.step($0, $1).state }
        if units[cursor - 1].codes.isEmpty {
            units.remove(at: cursor - 1)
            cursor -= 1
        }
        if keys.isEmpty { restart() }
    }

    mutating func delete() {
        divide()
        flush()
        guard cursor < units.count else { return }
        keepWords()
        let unit = units[cursor]
        if unit.isEnglish { cutWord(cursor) }
        let before = cursor
        replace(cursor, with: unit.codes.dropFirst())
        cursor = before
        settle()
    }

    mutating func moveLeft() {
        stand()
        if inside == 0 {
            guard cursor > 0 else { return }
            cursor -= 1
            inside = units[cursor].codes.count
        }
        inside -= 1
    }

    mutating func moveRight() {
        stand()
        guard cursor < units.count else { return }
        inside += 1
        if inside == units[cursor].codes.count { (cursor, inside) = (cursor + 1, 0) }
    }

    mutating func moveToStart() {
        stand()
        (cursor, inside) = (0, 0)
    }

    mutating func moveToEnd() {
        stand()
        (cursor, inside) = (units.count, 0)
    }

    /// Takes away what is behind the cursor and gives it back, with the cursor at its start. Nil, and
    /// no change, if there is nothing in front of the cursor.
    mutating func cutBehindCursor() -> Composition? {
        guard cursor > 0 || inside > 0 else { return nil }
        divide()
        stand()
        let place = place
        var rest = self
        rest.followsWord = false
        rest.keys.removeFirst(place)
        rest.units.removeFirst(cursor)
        rest.cursor = 0
        keys.removeLast(keys.count - place)
        units.removeLast(units.count - cursor)
        return rest
    }

    // MARK: Keys and units

    /// How many keys are in front of the cursor.
    private var place: Int { units[..<cursor].reduce(0) { $0 + $1.keys } }

    /// Asks the engine what the keys are.
    private mutating func read(cursor place: Int, options: Split.Options = []) {
        func split(_ options: Split.Options, before: UInt16, past: Past) -> Split? {
            let split = try? dictionary.split(
                keys.map { $0.kept ?? $0.typed }, uses: keys.map(\.use), cursor: place, options: options, before: before,
                past: past, now: context.now)
            return split?.units.reduce(0, { $0 + $1.keys }) == keys.count ? split : nil
        }
        // Without what it needs only for words, there is still kana.
        if let split = split(context.findsEnglish ? options.union(.english) : options, before: context.before, past: context.past)
            ?? split(options, before: 0, past: .none)
        {
            units = split.units
            state = split.state
        } else if units.reduce(0, { $0 + $1.keys }) != keys.count {
            units = keys.map { Split.Unit(keys: 1, codes: [$0.kept ?? $0.typed], isEnglish: true) }
            state = 0
        }
        var end = 0
        (cursor, inside) = (0, 0)
        while end < place {
            end += units[cursor].keys
            cursor += 1
        }
    }

    /// The last key is gone.
    private mutating func restart() {
        let followsWord = followsWord
        self = Composition(dictionary, context)
        self.followsWord = followsWord
    }

    /// What waiting keys are when no key follows: ん, or the letters.
    private func flushed(_ unit: Split.Unit) -> [Split.Unit] {
        let codes = waitsBehindWord ? [] : dictionary.flush(state)
        return (codes.count == unit.keys ? codes : unit.codes).map { Split.Unit(keys: 1, codes: [$0], isEnglish: $0 < 0x80) }
    }

    /// Makes codes of the waiting keys.
    private mutating func flush() {
        guard isWaiting else { return }
        let place = place
        let made = flushed(units[cursor - 1])
        for (i, unit) in made.enumerated() where unit.isEnglish {
            keys[place - made.count + i].kept = unit.codes[0]
            keys[place - made.count + i].isCut = true
        }
        units.replaceSubrange(cursor - 1..<cursor, with: made)
        // The kana in front has lost what made it, like the っ of tt.
        cursor -= 1
        settle()
        cursor += made.count
        state = 0
    }

    /// Everything that is shown stays what it is.
    private mutating func stand() {
        flush()
        keepWords()
        respell()
        var key = 0
        for unit in units {
            // The point of a number is no 。 without its digits.
            let code = unit.codes[0]
            if Ascii.isMark(code), dictionary.step(0, code).codes != [code] { keys[key].kept = code }
            for i in key..<key + unit.keys where keys[i].kept == nil { keys[i].isKana = true }
            key += unit.keys
        }
    }

    /// Kana that owe what they are to the keys around them get their usual keys, so that they stay the
    /// same when those change. An n is enough for ん in front of a consonant, a letter, and at the end.
    /// It goes backwards, because the new keys of one can be what the one in front of it leans on.
    private mutating func respell() {
        for i in units.indices.reversed() where !units[i].isEnglish && !units[i].isWaiting {
            let first = units[..<i].reduce(0) { $0 + $1.keys }
            let next = first + units[i].keys
            let state = keys[first..<next].reduce(0) { dictionary.step($0, $1.typed).state }
            if state == 0 { continue }
            if next < keys.count, keys[next].kept == nil, !units[i + 1].isEnglish {
                let on = dictionary.step(state, keys[next].typed)
                let fresh = dictionary.step(0, keys[next].typed)
                if on.state == fresh.state && on.codes == units[i].codes + fresh.codes { continue }
            } else if dictionary.flush(state) == units[i].codes {
                continue
            }
            replace(i, with: units[i].codes)
        }
    }

    /// The English words that are shown stay what they are.
    private mutating func keepWords() {
        var key = 0
        for unit in units {
            if unit.isEnglish { keys[key].kept = unit.codes[0] }
            key += unit.keys
        }
    }

    /// The letters around one are what is left of a word.
    private mutating func cutWord(_ index: Int) {
        var from = index
        while from > 0, !units[from].isFirst, units[from - 1].isEnglish { from -= 1 }
        var end = index + 1
        while end < units.count, units[end].isEnglish, !units[end].isFirst { end += 1 }
        let first = units[..<from].reduce(0) { $0 + $1.keys }
        for i in first..<first + end - from { keys[i].isCut = true }
    }

    /// A key is typed at `place`. The word in front of it is read anew if the key goes into it, if it had
    /// been cut, or if the key might make kana with its last letters. The kana in front may turn out to
    /// be a part of the word that is typed.
    private mutating func release(_ place: Int) {
        var from = place
        while from > 0, keys[from - 1].kept != nil { from -= 1 }
        if from < place {
            let state = keys[from..<place].reduce(0) { dictionary.step($0, $1.typed).state }
            let isInside = place < keys.count && keys[place].kept != nil
            guard isInside || keys[place - 1].isCut || state != 0 else { return }
            for i in from..<place {
                keys[i].kept = nil
                keys[i].isCut = false
            }
        }
        while from > 0, keys[from - 1].kept == nil, !keys[from - 1].isSpelled {
            from -= 1
            keys[from].isKana = false
        }
    }

    /// Puts codes with their usual keys in the place of a unit. The cursor stays behind them if it
    /// was behind the unit.
    private mutating func replace(_ index: Int, with codes: some Collection<UInt8>) {
        let first = units[..<index].reduce(0) { $0 + $1.keys }
        let old = units[index]
        if codes.isEmpty {
            keys.removeSubrange(first..<first + old.keys)
            units.remove(at: index)
            if cursor > index { cursor -= 1 }
            if old.isFirst && index < units.count && units[index].isEnglish { units[index].isFirst = true }
            if keys.isEmpty { restart() }
            return
        }
        var spelled = codes.flatMap { dictionary.spelling($0) }.map { Key(typed: $0, isSpelled: true) }
        if codes.elementsEqual(old.codes) {
            for i in spelled.indices { spelled[i].source = [] }
            spelled[0].source = keys[first..<first + old.keys].flatMap(\.original)
        }
        keys.replaceSubrange(first..<first + old.keys, with: spelled)
        units[index] = Split.Unit(keys: spelled.count, codes: Array(codes))
    }

    /// Makes two units of one that the cursor is in, each with its usual keys. Until something is
    /// changed there, it keeps the keys that were typed.
    private mutating func divide() {
        guard inside > 0 else { return }
        let codes = units[cursor].codes
        let parts = [codes[..<inside], codes[inside...]].map { part in
            Split.Unit(keys: part.reduce(0) { $0 + dictionary.spelling($1).count }, codes: Array(part))
        }
        let spelled = codes.flatMap { dictionary.spelling($0) }
        let place = place
        keys.replaceSubrange(place..<place + units[cursor].keys, with: spelled.map { Key(typed: $0, isSpelled: true) })
        units.replaceSubrange(cursor...cursor, with: parts)
        (cursor, inside) = (cursor + 1, 0)
    }

    /// Rewrites the keys in front of the cursor if they only made their codes thanks to what followed
    /// them, like the n of nka. In front of a letter that n is enough.
    private mutating func settle(inFrontOfLetter: Bool = false) {
        guard cursor > 0, !units[cursor - 1].isEnglish, !units[cursor - 1].isWaiting else { return }
        let unit = units[cursor - 1]
        let place = place
        var state: UInt8 = 0
        var codes: [UInt8] = []
        for key in keys[place - unit.keys..<place] {
            let step = dictionary.step(state, key.typed)
            state = step.state
            codes += step.codes
        }
        if state == 0 || (inFrontOfLetter && dictionary.flush(state) == unit.codes) { return }
        replace(cursor - 1, with: unit.codes)
        // The one in front may have leaned on the key that is gone now, like the first of two っ.
        cursor -= 1
        settle()
        cursor += 1
    }
}
