/// Conversion: cutting the reading into phrases, and the keys that pick among candidates.
extension Session {
    /// Converts what has been typed.
    func convert() {
        let source = composition
        composition.finish()
        let reading = composition.reading(settings.width)
        var clauses = clauses(reading) ?? [plainClause(reading)]
        // What is no word was made up for what is registered for it, and what is shown already needs no
        // conversion. But 住所 is still a word when it stands for one.
        let isWord = clauses.count == 1 && clauses[0].candidate.string != reading.text(katakana: false)
        if !isWord, !registered(reading).isEmpty,
           let whole = self.clauses(reading, fixed: [reading.count], registeredAt: 0), whole.count == 1
        {
            clauses = whole
        }
        stage = .converting(Conversion(source: source, reading: reading, clauses: clauses))
    }

    /// Makes one phrase of everything and writes it as a function key says.
    func convert(toForm number: Int) {
        guard let form = Form.pressed(number, previous: nil) else { return }
        let source = composition
        composition.finish()
        let reading = composition.reading(settings.width)
        let clauses = clauses(reading, fixed: [reading.count]) ?? [plainClause(reading)]
        var conversion = Conversion(
            source: source, reading: reading, clauses: clauses.count == 1 ? clauses : [plainClause(reading)])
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
            // All is as it was, with the cursor and the keys that waited there.
            composition = conversion.source
            composition.context = context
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

    /// The phrases the engine cuts a reading into, or nil if it cannot. If it is only one, it can also be
    /// what is `registered`, by default after the first choice.
    private func clauses(_ reading: Reading, fixed: [Int] = [], registeredAt place: Int = 1) -> [Conversion.Clause]? {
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
            choices.add(others(range, before: clauses.last?.choices.candidate(0).rightID ?? front.rightID), at: 2)
            choices.add(figures(phrase.candidates[0]), at: 2)
            if phrase.length == reading.count { choices.add(registered(reading), at: place) }
            // The last one that is seen without turning the page.
            choices.add([typed(reading, range, like: phrase.candidates[0])], at: 8)
            clauses.append(.init(start: phrase.start, length: phrase.length, choices: choices))
        }
        return end == reading.count && !clauses.isEmpty ? clauses : nil
    }

    /// What the user dictionary has for all of an input and the engine does not put into sentences: texts
    /// that stand alone, and what is read as the keys that were typed, such as ty, or as the kana that they
    /// make if a part of them is taken for an English word.
    private func registered(_ reading: Reading) -> [Candidate] {
        if past.user.isEmpty { return [] }
        let keys = composition.allKeys
        return registered(for: reading.codes).filter(\.standsAlone)
            + (keys == reading.codes ? [] : registered(for: keys)) + registeredInKana(reading)
    }

    func registeredInKana(_ reading: Reading) -> [Candidate] {
        guard !past.user.isEmpty, reading.hasLetters, case let kana = composition.kana, kana != reading.codes else { return [] }
        return registered(for: kana)
    }

    private func registered(for codes: [UInt8]) -> [Candidate] {
        past.user.find(codes).map { text, kind in
            let part = Candidate.Part(reading: codes.count, readingHead: codes.count, text: text.count, textHead: text.count)
            return Candidate(
                isRegistered: true, standsAlone: kind == .text, rightID: 0, parts: [part], reading: codes, text: text)
        }
    }

    /// The same phrases with candidates that are looked up once more, behind the ones that are chosen.
    func renewed(_ conversion: Conversion) -> Conversion {
        var conversion = conversion
        let new = clauses(conversion.reading, fixed: conversion.clauses.map(\.length)) ?? []
        for (i, clause) in conversion.clauses.enumerated() {
            var choices = ChoiceList([clause.choices.candidate(clause.selected)])
            if new.indices.contains(i) { choices.add(new[i].choices.indices.map(new[i].choices.candidate), at: 1) }
            conversion.clauses[i].choices = choices
            conversion.clauses[i].selected = 0
        }
        return conversion
    }

    /// The date or the time that a phrase such as 今日は or 今 speaks of, with the same particles.
    private func figures(_ first: Candidate) -> [Candidate] {
        guard first.parts.count == 1, let part = first.parts.first, part.readingHead <= first.reading.count,
              part.textHead <= first.text.count
        else { return [] }
        let word = Kana.hiragana(first.reading[..<part.readingHead])
        return Today.written(word, now: now(), in: calendar).compactMap { head, text in
            guard let codes = Kana.encode(head) else { return nil }
            let reading = codes + first.reading[part.readingHead...]
            let head = Array(text.utf8)
            let whole = head + first.text[part.textHead...]
            let part = Candidate.Part(
                reading: reading.count, readingHead: codes.count, text: whole.count, textHead: head.count)
            let candidate = Candidate(rightID: first.rightID, parts: [part], reading: reading, text: whole)
            let widths = Reading(reading, english: reading.map { _ in false }, rule: settings.width)
            return Restyle.map(candidate, Restyle.widths(widths, 0..<widths.count))
        }
    }

    /// The keys of a phrase as they were typed, with what stands behind a noun in kana: mozcを, but neyou.
    private func typed(_ reading: Reading, _ range: Range<Int>, like first: Candidate) -> Candidate {
        var split = range.upperBound
        if let part = first.parts.first, part.readingHead < range.count {
            let head = String(decoding: first.text.prefix(part.textHead), as: UTF8.self).unicodeScalars
            let kana: ClosedRange<Unicode.Scalar> = "ぁ"..."ゖ"
            // 寝よ and 食べ have an ending behind them. A word all in kana may be a name that is not known.
            let isInflected = head.last.map(kana.contains) == true && !head.allSatisfy(kana.contains)
            let at = range.lowerBound + part.readingHead
            let tail = reading.text(at..<range.upperBound, katakana: false)
            if !isInflected, Self.behindNouns.contains(where: tail.hasPrefix) { split = at }
        }
        let keys = composition.keys(in: range.lowerBound..<split)
        let tail = split..<range.upperBound
        let text = keys + Array(reading.text(tail, katakana: false).utf8)
        let part = Candidate.Part(
            reading: keys.count + tail.count, readingHead: keys.count, text: text.count, textHead: keys.count)
        return Candidate(rightID: 0, parts: [part], reading: keys + reading.codes[tail], text: text)
    }

    /// How everything begins that follows a noun, but not the endings of 見た and 寝よう.
    private static let behindNouns = [
        "を", "が", "は", "に", "へ", "と", "で", "も", "の", "や", "か", "まで", "より", "だ", "なら", "など", "じゃ", "って",
        "こそ", "しか", "さえ", "ばかり", "くらい", "ぐらい",
    ]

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
