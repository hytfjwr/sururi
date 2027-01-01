/// Keys before there is a conversion: nothing typed yet, typing, and picking a suggestion.
extension Session {
    /// Nothing is being typed.
    func idle(_ key: KeyPress, _ reply: inout Reply) {
        switch key.key {
        case .eisu where !key.control:
            switchMode(.roman, &reply)
        case .kana where !key.control:
            switchMode(.hiragana, &reply)
        case .character(let c) where mode != .roman && !key.control:
            composition.insert(c)
            stage = .composing
            suggest()
        case .space where mode != .roman && !key.control:
            // Behind an English word a space belongs to it.
            composition.followsWord = false
            let isFull = settings.fullWidthSpace && !(settings.findsEnglish && Self.endsInWord(front.text))
            if isFull != key.shift {
                reply.commit = "\u{3000}"
                space = Records.wideSpace
            } else {
                reply.handled = false
                space = Records.space
            }
        default:
            // The app gets the key, and may move the cursor or add text with it.
            reply.handled = false
            breakContext()
        }
    }

    func composing(_ key: KeyPress, _ reply: inout Reply) {
        switch key.key {
        case .character(let c):
            if !composition.isFull && composition.insert(c) {
                suggest()
            } else if composition.isAtEnd {
                goOn(with: c, &reply)
            } else {
                makeRoom(for: c, &reply)
            }
        case .space:
            convert()
        case .enter:
            commitAll(&reply)
        case .tab, .down:
            if let first = firstToChoose, !(key.key == .tab && key.shift) { stage = .choosing(first) }
        case .backspace:
            composition.backspace()
            edited()
        case .delete:
            composition.delete()
            edited()
        case .left:
            composition.moveLeft()
            edited()
        case .right:
            composition.moveRight()
            edited()
        case .home:
            composition.moveToStart()
            edited()
        case .end:
            composition.moveToEnd()
            edited()
        case .escape:
            startOver()
        case .function(let number):
            convert(toForm: number)
        case .eisu:
            commitAll(&reply)
            switchMode(.roman, &reply)
        case .kana:
            if mode == .katakana { switchMode(.hiragana, &reply) }
        case .up, .pageUp, .pageDown, .foreign, .other:
            break
        }
    }

    func choosing(_ selected: Int, _ key: KeyPress, _ reply: inout Reply) {
        let count = suggestions.count
        switch key.key {
        case .tab, .space, .down, .up:
            let back = key.key == .up || (key.key != .down && key.shift)
            if !back {
                stage = .choosing((selected + 1) % count)
            } else if selected > 0 {
                stage = .choosing(selected - 1)
            } else {
                stopChoosing()
            }
        case .enter:
            commitAll(&reply)
        case .character(let c) where (0x31...0x39).contains(c):
            let index = Int(c - 0x31)
            if index < count { stage = .choosing(index) }
        case .character(let c):
            goOn(with: c, &reply)
        case .backspace, .delete, .escape:
            stopChoosing()
        case .left, .right, .home, .end, .function:
            stage = .composing
            composing(key, &reply)
        case .eisu:
            commitAll(&reply)
            switchMode(.roman, &reply)
        case .kana, .pageUp, .pageDown, .foreign, .other:
            break
        }
    }

    private func stopChoosing() {
        stage = .composing
        suggest()
    }

    /// The choices are out of date. What has been chosen is a part of the text by now and stays.
    func renewChoices() {
        switch stage {
        case .composing:
            suggest()
        case .choosing(let selected):
            suggestions = ChoiceList([suggestions.candidate(selected)])
            suggestsTyped = suggestsTyped && selected == 0
            stage = .choosing(0)
        case .converting(let conversion):
            stage = .converting(renewed(conversion))
        case .ways(let asked):
            stage = asked.source
            renewChoices()
        case .empty:
            break
        }
    }

    /// Commits what is shown and types a key behind it. Between two English words comes a space.
    func goOn(with key: UInt8, _ reply: inout Reply) {
        var isTyped = false
        if case .composing = stage { isTyped = true }
        let followedWord = composition.followsWord
        commitAll(&reply, goesOn: true)
        let text = Array(reply.commit.utf8)
        // A number that a space sets apart is one of the words, as in iPhone 15 Pro.
        let goesOn = followedWord && text.first == 0x20 && text.allSatisfy { $0 < 0x80 }
        composition.followsWord = settings.findsEnglish && !isTyped && (goesOn || Self.endsInWord(text))
        composition.insert(key)
        stage = .composing
        suggest()
    }

    /// Commits only what is in front of the cursor, so that a key can be typed there. At the very start
    /// there is nothing to commit, but still room for one more kana, which can be then. If the cursor goes
    /// back to the start each time, there is an end to that, and the key does nothing.
    private func makeRoom(for key: UInt8, _ reply: inout Reply) {
        guard var rest = composition.cutBehindCursor() else {
            if composition.hasRoom(8) { composition.insert(key) }
            return suggest()
        }
        commitAll(&reply, goesOn: true)
        reply.isPartial = true
        rest.context = context
        rest.insert(key)
        composition = rest
        stage = .composing
        suggest()
    }

    /// Whether the last thing in a text is an English word, perhaps one like EC2 or C++.
    static func endsInWord(_ text: [UInt8]) -> Bool {
        guard let last = text.last(where: { !Ascii.isDigit($0) && $0 != 0x2B && $0 != 0x23 }) else { return false }
        return Ascii.isLetter(last)
    }

    /// Follows an edit of the composition.
    private func edited() {
        if composition.isEmpty { startOver() } else { suggest() }
    }

    /// Takes away what has been typed. The next word still gets a space if this one had.
    private func startOver() {
        let followsWord = composition.followsWord
        discard()
        composition.followsWord = followsWord
    }

    /// Looks for suggestions for what has been typed.
    func suggest() {
        suggestions = ChoiceList([])
        suggestsTyped = false
        guard settings.suggests, !isPrivate, composition.isAtEnd else { return }
        let reading = composition.settledCodes
        let typed = composition.typed
        guard reading.count <= DictionaryFile.maxReading,
              var found = try? dictionary.predict(
                  reading, state: composition.state, typed: typed.keys, spans: typed.spans, front: front, past: past,
                  now: now(), limit: 9)
        else { return }
        // An older history has some that would not be recorded any more.
        found.removeUsed { Discretion.judge($0) != .plain }
        if reading.contains(where: { $0 < 0x80 }) {
            let input = composition.reading(settings.width)
            var list = Restyle.suggestions(found, for: input, rule: settings.width)
            // A word that nobody knows looks like a mistake, but what was typed comes first.
            if list.first?.isCorrection == true, composition.hasWord {
                let typed = asTyped()
                list.removeAll { $0.text == typed.text }
                suggestsTyped = !list.isEmpty
                if suggestsTyped { list = [typed] + list.prefix(8) }
            }
            // As many as the engine gives for a reading, and all together no more than it was asked for.
            var words: [Candidate] = []
            for word in registeredInKana(input).prefix(5) where !(list + words).contains(where: { $0.text == word.text }) {
                words.append(word)
            }
            list.insert(contentsOf: words, at: suggestsTyped ? 1 : 0)
            suggestions = ChoiceList(Array(list.prefix(9)))
        } else {
            suggestions = ChoiceList(found)
        }
    }
}
