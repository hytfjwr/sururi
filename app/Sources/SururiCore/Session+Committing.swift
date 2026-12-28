/// Commits, the records they leave, and what they leave in front of the next input.
extension Session {
    /// A commit ending in one of these ends its sentence.
    private static let sentenceEnds: Set<Unicode.Scalar> = ["。", "．", ".", "！", "？", "!", "?", "\n"]

    /// Commits what is shown, whatever the stage.
    func commitAll(_ reply: inout Reply) {
        switch stage {
        case .empty:
            return
        case .composing:
            let reading = composition.reading(settings.width)
            let text = reading.text(katakana: mode == .katakana)
            write([Segment(reading: reading.codes, text: Array(text.utf8))], rightID: 0, flags: Records.direct, &reply)
        case .choosing(let selected):
            let candidate = suggestions.candidate(selected)
            write(Segment.of(candidate), rightID: candidate.rightID, flags: 0, &reply)
        case .converting(let conversion):
            let candidates = conversion.clauses.map(\.candidate)
            write(candidates.flatMap(Segment.of), rightID: candidates.last?.rightID ?? 0, flags: 0, &reply)
        }
        discard()
    }

    private func write(_ segments: [Segment], rightID: UInt16, flags: UInt8, _ reply: inout Reply) {
        guard let last = segments.last else { return }
        reply.commit = composition.lead + String(decoding: segments.flatMap(\.text), as: UTF8.self)
        let time = now()
        if records && !isPrivate {
            let goesOn = openSentence.map { time >= $0 && time - $0 <= 60 } ?? false
            // A space is not a part of the words around it, but of the sentence.
            let between = composition.lead.isEmpty ? space : Records.space
            reply.rows = Records.rows(segments, time: time, flags: goesOn ? flags | Records.continues | between : flags)
        }
        space = 0
        // A record must not go on from text that left none.
        let ended = reply.commit.unicodeScalars.last.map(Self.sentenceEnds.contains) ?? false
        openSentence = reply.rows.isEmpty || ended ? nil : time
        front = isPrivate ? .none : Front(reading: last.reading, text: last.text, rightID: rightID)
    }
}
