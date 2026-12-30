/// Commits, the records they leave, and what they leave in front of the next input.
extension Session {
    /// A commit ending in one of these ends its sentence.
    private static let sentenceEnds: Set<Unicode.Scalar> = ["。", "．", ".", "！", "？", "!", "?", "\n"]

    /// Commits what is shown, whatever the stage. It `goesOn` if more is typed behind it at once.
    func commitAll(_ reply: inout Reply, goesOn: Bool = false) {
        switch stage {
        case .empty:
            return
        case .composing:
            if !goesOn { composition.completeWords() }
            let typed = asTyped()
            write(Self.direct(typed), rightID: typed.rightID, &reply)
        case .choosing(let selected):
            let candidate = suggestions.candidate(selected)
            let isTyped = suggestsTyped && selected == 0
            let segments = isTyped ? Self.direct(candidate) : Segment.of(candidate)
            write(segments, rightID: candidate.rightID, isKept: !candidate.standsAlone, &reply)
        case .converting(let conversion):
            let candidates = conversion.clauses.map(\.candidate)
            let isKept = !candidates.contains(where: \.standsAlone)
            write(candidates.flatMap(Segment.of), rightID: candidates.last?.rightID ?? 0, isKept: isKept, &reply)
        }
        discard()
    }

    /// The keys of what is being typed, if they make neither kana nor a word. An abbreviation is like that.
    public var strayKeys: String? {
        guard case .composing = stage, !composition.hasEnglish, composition.reading(settings.width).hasLetters else { return nil }
        return String(decoding: composition.allKeys, as: UTF8.self)
    }

    /// What has been typed without a conversion. If there are words in letters, it is cut into phrases,
    /// so that they are remembered as words.
    func asTyped() -> Candidate {
        let reading = composition.reading(settings.width)
        let isKatakana = mode == .katakana
        var candidate = Candidate.plain(reading.codes, reading.text(katakana: isKatakana))
        guard reading.hasLetters, reading.count <= DictionaryFile.maxReading,
              let phrases = try? dictionary.convert(reading.codes, front: front, past: past, now: now(), limit: 1)
        else { return candidate }
        var parts: [Candidate.Part] = []
        var end = 0
        for phrase in phrases {
            guard phrase.start == end, phrase.length >= 1, end + phrase.length <= reading.count else { return candidate }
            end += phrase.length
            let head = phrase.candidates.first?.parts.first?.readingHead ?? phrase.length
            func length(_ count: Int) -> Int {
                reading.text(phrase.start..<phrase.start + min(count, phrase.length), katakana: isKatakana).utf8.count
            }
            parts.append(.init(reading: phrase.length, readingHead: head, text: length(phrase.length), textHead: length(head)))
        }
        guard end == reading.count, parts.reduce(0, { $0 + $1.text }) == candidate.text.count else { return candidate }
        candidate.parts = parts
        candidate.rightID = phrases.last?.candidates.first?.rightID ?? 0
        return candidate
    }

    /// Nobody chose how the phrases in kana are written.
    private static func direct(_ candidate: Candidate) -> [Segment] {
        Segment.of(candidate).map { segment in
            var segment = segment
            segment.isDirect = !segment.reading.contains(where: Ascii.isLetter)
            return segment
        }
    }

    /// A text of the user dictionary is not kept in the history: it is there already, and is to be gone when
    /// the person takes it out of there.
    private func write(_ segments: [Segment], rightID: UInt16, isKept: Bool = true, _ reply: inout Reply) {
        guard let first = segments.first, let last = segments.last else { return }
        let lead = composition.lead(first.text)
        reply.commit = lead + String(decoding: segments.flatMap(\.text), as: UTF8.self)
        let time = now()
        var rows: [UInt8] = []
        if records && !isPrivate && isKept {
            let goesOn = openSentence.map { time >= $0 && time - $0 <= 60 } ?? false
            if !goesOn { held = [] }
            // A space is not a part of the words around it, but of the sentence.
            let between = lead.isEmpty ? space : Records.space
            let verdict = Discretion.judge(segments.flatMap(\.text))
            // Two numbers in a row are no sentence yet.
            let begins = !goesOn || (verdict == .doubtful && !held.isEmpty)
            if verdict != .secret { rows = Records.rows(segments, time: time, flags: begins ? 0 : Records.continues | between) }
            if verdict == .doubtful && begins {
                held = rows
            } else if !rows.isEmpty {
                reply.rows = held + rows
                held = []
            }
        }
        space = 0
        // A record must not go on from text that left none.
        let ended = reply.commit.unicodeScalars.last.map(Self.sentenceEnds.contains) ?? false
        openSentence = rows.isEmpty || ended ? nil : time
        front = isPrivate ? .none : Front(reading: last.reading, text: last.text, rightID: rightID)
    }
}
