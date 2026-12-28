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
            if settings.fullWidthSpace != key.shift {
                reply.commit = "\u{3000}"
            } else {
                reply.handled = false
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
            composition.insert(c)
            suggest()
        case .space:
            convert()
        case .enter:
            commitAll(&reply)
        case .tab, .down:
            if !suggestions.isEmpty && !(key.key == .tab && key.shift) { stage = .choosing(0) }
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
            discard()
        case .function(let number):
            convert(toForm: number)
        case .eisu:
            commitAll(&reply)
            switchMode(.roman, &reply)
        case .kana:
            if mode == .katakana { switchMode(.hiragana, &reply) }
        case .up, .pageUp, .pageDown, .other:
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
            } else {
                stage = selected == 0 ? .composing : .choosing(selected - 1)
            }
        case .enter:
            commitAll(&reply)
        case .character(let c) where (0x31...0x39).contains(c):
            let index = Int(c - 0x31)
            if index < count { stage = .choosing(index) }
        case .character(let c):
            commitAll(&reply)
            composition.insert(c)
            stage = .composing
            suggest()
        case .backspace, .delete, .escape:
            stage = .composing
        case .left, .right, .home, .end, .function:
            stage = .composing
            composing(key, &reply)
        case .eisu:
            commitAll(&reply)
            switchMode(.roman, &reply)
        case .kana, .pageUp, .pageDown, .other:
            break
        }
    }

    /// Follows an edit of the composition.
    private func edited() {
        if composition.isEmpty { discard() } else { suggest() }
    }

    /// Looks for suggestions for what has been typed.
    func suggest() {
        suggestions = ChoiceList([])
        guard settings.suggests, !isPrivate, composition.isAtEnd else { return }
        let reading = composition.settledCodes
        guard reading.count <= DictionaryFile.maxReading,
              let found = try? dictionary.predict(
                  reading, state: composition.state, typed: composition.typed, front: front, past: past, now: now(),
                  limit: 9)
        else { return }
        if reading.contains(where: { $0 < 0x80 }) {
            suggestions = ChoiceList(Restyle.suggestions(found, rule: settings.width, literal: composition.isLiteral))
        } else {
            suggestions = ChoiceList(found)
        }
    }
}
