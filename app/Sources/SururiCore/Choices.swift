/// A suggestion, or one way to write a phrase.
public struct Choice: Equatable, Sendable {
    public var text: String
    /// The input had a mistake that this one corrects.
    public var isCorrection: Bool
    /// The person has used it before.
    public var isUsed: Bool
    /// It is in the user dictionary.
    public var isRegistered: Bool
    public var reading: [UInt8]
    public var rightID: UInt16
    public var parts: [Candidate.Part]

    init(_ candidate: Candidate) {
        text = candidate.string
        isCorrection = candidate.isCorrection
        isUsed = candidate.isUsed
        isRegistered = candidate.isRegistered
        reading = candidate.reading
        rightID = candidate.rightID
        parts = candidate.parts
    }
}

/// The choices of a panel. Those that come from the engine as they are stay unread until asked for.
public struct ChoiceList: RandomAccessCollection, Sendable {
    private enum Storage: Sendable {
        case engine(Candidates)
        case list([Candidate])
    }

    private let storage: Storage
    /// More choices, and where they stand in the whole list, in that order.
    private var added: [(index: Int, candidate: Candidate)] = []

    init(_ candidates: Candidates) { storage = .engine(candidates) }
    init(_ candidates: [Candidate]) { storage = .list(candidates) }

    public var startIndex: Int { 0 }
    public var endIndex: Int { stored + added.count }

    private var stored: Int {
        switch storage {
        case .engine(let candidates): candidates.count
        case .list(let candidates): candidates.count
        }
    }

    public subscript(i: Int) -> Choice { Choice(candidate(i)) }

    /// Adds those that are not there yet, the first at `index`, or at the end of a shorter list.
    mutating func add(_ candidates: [Candidate], at index: Int) {
        var index = Swift.min(index, count)
        for candidate in candidates where !contains(text: candidate.text) {
            for i in added.indices where added[i].index >= index { added[i].index += 1 }
            let place = added.firstIndex { $0.index > index } ?? added.count
            added.insert((index, candidate), at: place)
            index += 1
        }
    }

    private func contains(text: [UInt8]) -> Bool {
        if added.contains(where: { $0.candidate.text == text }) { return true }
        return switch storage {
        case .engine(let candidates): candidates.contains(text: text)
        case .list(let candidates): candidates.contains { $0.text == text }
        }
    }

    func candidate(_ i: Int) -> Candidate {
        var before = 0
        for more in added where more.index <= i {
            if more.index == i { return more.candidate }
            before += 1
        }
        return switch storage {
        case .engine(let candidates): candidates[i - before]
        case .list(let candidates): candidates[i - before]
        }
    }
}
