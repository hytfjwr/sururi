/// A reading cut into phrases, and what the person has picked for each.
struct Conversion {
    struct Clause {
        var start: Int
        var length: Int
        var choices: ChoiceList
        var selected = 0
        /// A function key's way of writing, which replaces the candidate that is selected.
        var form: (form: Form, candidate: Candidate)?

        var range: Range<Int> { start..<start + length }
        /// What a commit writes for this phrase.
        var candidate: Candidate { form?.candidate ?? choices.candidate(selected) }
    }

    /// What had been typed, as it was before nothing more was to come.
    let source: Composition
    let reading: Reading
    var clauses: [Clause]
    var focus = 0
    var showsPanel = false

    /// `lead` is what stands in front of all phrases.
    func marked(lead: String) -> Marked {
        var marked = Marked()
        if !lead.isEmpty { marked = Marked(segments: [.init(text: lead, style: .phrase)], cursor: lead.utf16.count) }
        for (i, clause) in clauses.enumerated() {
            let text = clause.candidate.preview
            if i < focus { marked.cursor += text.utf16.count }
            marked.segments.append(.init(text: text, style: i == focus ? .focused : .phrase))
        }
        return marked
    }

    var panel: Panel {
        showsPanel ? .candidates(clauses[focus].choices, selected: clauses[focus].selected) : .hidden
    }

    /// Moves to another candidate of the focused phrase and shows them. Leaving a form starts at
    /// the first.
    mutating func turn(by delta: Int, wraps: Bool) {
        showsPanel = true
        var clause = clauses[focus]
        let count = clause.choices.count
        if clause.form != nil {
            clause.form = nil
            clause.selected = 0
        } else if wraps {
            clause.selected = (clause.selected + delta % count + count) % count
        } else {
            clause.selected = min(max(clause.selected + delta, 0), count - 1)
        }
        clauses[focus] = clause
    }

    mutating func focus(on index: Int) {
        focus = (index + clauses.count) % clauses.count
        showsPanel = false
    }

    /// The candidate with a number on the page that is shown.
    func index(ofNumber number: Int) -> Int { clauses[focus].selected / 9 * 9 + number - 1 }

    /// Picks a candidate of the focused phrase and goes on to the next one.
    mutating func pick(_ index: Int) {
        if !clauses[focus].choices.indices.contains(index) { return }
        clauses[focus].selected = index
        clauses[focus].form = nil
        showsPanel = false
        if focus + 1 < clauses.count { focus += 1 }
    }
}

extension Candidate {
    private static let maxPreview = 60

    /// How it is shown before it is committed. A text that stands alone may have many lines, which would
    /// move everything around it.
    var preview: String {
        let whole = string
        guard standsAlone else { return whole }
        let line = whole.prefix { !$0.isNewline }.prefix(Self.maxPreview)
        return line.endIndex == whole.endIndex ? whole : line + "…"
    }

    /// Text that no word of the dictionary stands behind: one phrase without particles.
    static func plain(_ reading: [UInt8], _ text: String) -> Candidate {
        let text = Array(text.utf8)
        let part = Part(reading: reading.count, readingHead: reading.count, text: text.count, textHead: text.count)
        return Candidate(rightID: 0, parts: [part], reading: reading, text: text)
    }
}
