/// Conversion: cutting the reading into phrases, and the keys that pick among candidates.
extension Session {
    /// Converts what has been typed.
    func convert() {
        composition.finish()
        let reading = composition.reading(settings.width)
        let clauses = clauses(reading) ?? [plainClause(reading)]
        stage = .converting(Conversion(reading: reading, lead: composition.lead, clauses: clauses))
    }

    /// Makes one phrase of everything and writes it as a function key says.
    func convert(toForm number: Int) {
        guard let form = Form.pressed(number, previous: nil) else { return }
        composition.finish()
        let reading = composition.reading(settings.width)
        let clauses = clauses(reading, fixed: [reading.count]) ?? [plainClause(reading)]
        var conversion = Conversion(
            reading: reading, lead: composition.lead, clauses: clauses.count == 1 ? clauses : [plainClause(reading)])
        apply(form, to: &conversion)
        stage = .converting(conversion)
    }

    func converting(_ conversion: Conversion, _ key: KeyPress, _ reply: inout Reply) {
        var conversion = conversion
        switch key.key {
        case .space, .tab:
            conversion.turn(by: key.shift ? -1 : 1, wraps: true)
        case .down:
            conversion.turn(by: 1, wraps: true)
        case .up:
            conversion.turn(by: -1, wraps: true)
        case .pageDown:
            conversion.turn(by: 9, wraps: false)
        case .pageUp:
            conversion.turn(by: -9, wraps: false)
        case .left:
            if key.shift { resize(&conversion, by: -1) } else { conversion.focus(on: conversion.focus - 1) }
        case .right:
            if key.shift { resize(&conversion, by: 1) } else { conversion.focus(on: conversion.focus + 1) }
        case .home:
            conversion.focus(on: 0)
        case .end:
            conversion.focus(on: conversion.clauses.count - 1)
        case .enter:
            commitAll(&reply)
            return
        case .escape, .backspace, .delete:
            composition.moveToEnd()
            stage = .composing
            suggest()
            return
        case .character(let c) where conversion.showsPanel && (0x31...0x39).contains(c):
            conversion.pick(conversion.index(ofNumber: Int(c - 0x30)))
        case .character(let c):
            goOn(with: c, &reply)
            return
        case .function(let number):
            let previous = conversion.clauses[conversion.focus].form?.form
            if let form = Form.pressed(number, previous: previous) { apply(form, to: &conversion) }
        case .eisu:
            commitAll(&reply)
            switchMode(.roman, &reply)
            return
        case .kana, .foreign, .other:
            break
        }
        stage = .converting(conversion)
    }

    private func apply(_ form: Form, to conversion: inout Conversion) {
        let range = conversion.clauses[conversion.focus].range
        let candidate = form.candidate(
            kana: {
                let codes = Array(conversion.reading.codes[range])
                let english = Array(conversion.reading.english[range])
                if english.contains(true), let kana = composition.kana(in: range) { return Reading(kana, rule: settings.width) }
                return Reading(codes, english: english, rule: settings.width)
            },
            keys: { composition.keys(in: range) })
        conversion.clauses[conversion.focus].form = (form, candidate)
        conversion.showsPanel = false
    }

    /// Makes the focused phrase longer or shorter and converts again. The phrases in front of it
    /// stay as they are.
    private func resize(_ conversion: inout Conversion, by delta: Int) {
        let focus = conversion.focus
        let clause = conversion.clauses[focus]
        let length = clause.length + delta
        guard length >= 1, clause.start + length <= conversion.reading.count else { return }
        let fixed = conversion.clauses[..<focus].map(\.length) + [length]
        guard let new = clauses(conversion.reading, fixed: fixed), new.count > focus else { return }
        conversion.clauses = Array(conversion.clauses[..<focus] + new[focus...])
        conversion.showsPanel = false
    }

    /// The phrases the engine cuts a reading into, or nil if it cannot.
    private func clauses(_ reading: Reading, fixed: [Int] = []) -> [Conversion.Clause]? {
        guard reading.count <= DictionaryFile.maxReading,
              let phrases = try? dictionary.convert(reading.codes, fixed: fixed, front: front, past: past, now: now())
        else { return nil }
        var clauses: [Conversion.Clause] = []
        var end = 0
        for phrase in phrases {
            guard phrase.start == end, phrase.length >= 1, phrase.start + phrase.length <= reading.count,
                  !phrase.candidates.isEmpty
            else { return nil }
            end = phrase.start + phrase.length
            let range = phrase.start..<end
            var choices = reading.codes[range].contains { $0 < 0x80 }
                ? ChoiceList(Restyle.phrase(phrase.candidates, reading, range))
                : ChoiceList(phrase.candidates)
            let others = others(range, before: clauses.last?.choices.candidate(0).rightID ?? front.rightID)
            if !others.isEmpty { choices.add(others, at: 2) }
            clauses.append(.init(start: phrase.start, length: phrase.length, choices: choices))
        }
        return end == reading.count && !clauses.isEmpty ? clauses : nil
    }

    /// What a phrase can be when its keys are read in the other language, such as demo for でも.
    private func others(_ range: Range<Int>, before: UInt16) -> [Candidate] {
        guard let units = composition.other(range, before: before) else { return [] }
        let reading = Reading(units, rule: settings.width)
        let limit = reading.hasLetters ? 1 : 3
        guard let phrases = try? dictionary.convert(
            reading.codes, fixed: [reading.count], front: .none, past: past, now: now(), limit: limit), phrases.count == 1
        else { return [] }
        if reading.codes.contains(where: { $0 < 0x80 }) {
            return Array(Restyle.phrase(phrases[0].candidates, reading, 0..<reading.count).prefix(limit))
        }
        return Array(phrases[0].candidates.prefix(limit))
    }

    /// Everything as one phrase in hiragana or katakana, for when the engine gives nothing.
    private func plainClause(_ reading: Reading) -> Conversion.Clause {
        let hiragana = reading.text(katakana: false)
        let katakana = reading.text(katakana: true)
        var list = [Candidate.plain(reading.codes, hiragana)]
        if katakana != hiragana { list.append(.plain(reading.codes, katakana)) }
        return .init(start: 0, length: reading.count, choices: ChoiceList(list))
    }
}
