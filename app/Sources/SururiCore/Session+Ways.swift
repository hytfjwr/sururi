/// Shift and Enter ask for other ways to say what has been typed. The session wants them with `Reply.question` and goes
/// on while they come. The field shows the text itself until one of them is committed.
extension Session {
    struct Asked {
        /// What there was before, to go back to.
        let source: Stage
        var ways: Ways
        /// The person has gone to one of them. Until then the text is what it was.
        var isChosen = false

        mutating func choose(_ index: Int) {
            ways.selected = index
            isChosen = true
        }
    }

    /// Whether other ways are wanted or on show.
    public var isAsking: Bool { if case .ways = stage { true } else { false } }

    /// Asks for other ways to say what is shown. What has only been typed is converted first, because they are made from
    /// the words and not from their sounds.
    func ask(_ reply: inout Reply) {
        let (before, typed) = (stage, composition)
        if case .composing = stage { convert() }
        let candidates: [Candidate]
        switch stage {
        case .choosing(let selected): candidates = [suggestions.candidate(selected)]
        case .converting(let conversion): candidates = conversion.clauses.map(\.candidate)
        case .empty, .composing, .ways: return
        }
        let text = candidates.map(\.string).joined()
        // For words in letters, and for a text that somebody has registered to be written like that, it is Enter.
        guard Self.hasJapanese(text), !candidates.contains(where: \.standsAlone) else {
            (stage, composition) = (before, typed)
            return commitAll(&reply)
        }
        stage = .ways(Asked(source: stage, ways: Ways(text)))
        reply.question = text
    }

    /// Kana or kanji, and not only the wide forms of signs and digits.
    private static func hasJapanese(_ text: String) -> Bool {
        text.unicodeScalars.contains { ("\u{3041}"..."\u{9FFF}").contains($0) }
    }

    /// Takes the ways to say `text` that have been found by now. With each call there are more of them or more is known about
    /// them, and with the last one it `isAll`.
    public func take(_ ways: [Way], for text: String, isAll: Bool = false) -> Reply {
        if case .ways(var asked) = stage, asked.ways.text == text {
            asked.ways.all = ways
            asked.ways.isComplete = isAll
            stage = .ways(asked)
        }
        return shown(Reply())
    }

    func choosingWay(_ asked: Asked, _ key: KeyPress, _ reply: inout Reply) {
        var asked = asked
        let count = asked.ways.all.count
        switch key.key {
        case .escape, .backspace, .delete:
            stage = asked.source
            return
        case _ where asked.ways.isInVain:
            // The window only says so. The key is for what there was before.
            stage = asked.source
            return press(key, &reply)
        case .character(let c) where count == 0 || !(0x31...0x39).contains(c):
            return goOn(with: c, &reply)
        case .eisu:
            commitAll(&reply)
            return switchMode(.roman, &reply)
        case _ where count == 0:
            // Nothing is committed before somebody has seen it.
            return
        case .enter:
            asked.choose(asked.ways.selected)
            stage = .ways(asked)
            return commitAll(&reply)
        case .space, .tab, .down, .up:
            let back = key.key == .up || (key.key != .down && key.shift)
            asked.choose((asked.ways.selected + (back ? count - 1 : 1)) % count)
        case .character(let c):
            let index = Int(c - 0x31)
            if index < count { asked.choose(index) }
        case .left, .right, .home, .end, .pageUp, .pageDown, .function, .kana, .foreign, .other:
            break
        }
        stage = .ways(asked)
    }
}
