/// A suggestion, or one way to write a phrase.
public struct Choice: Equatable, Sendable {
    public var text: String
    /// The input had a mistake that this one corrects.
    public var isCorrection: Bool
    /// The person has used it before.
    public var isUsed: Bool
    public var reading: [UInt8]
    public var rightID: UInt16
    public var parts: [Candidate.Part]

    init(_ candidate: Candidate) {
        text = candidate.string
        isCorrection = candidate.isCorrection
        isUsed = candidate.isUsed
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

    init(_ candidates: Candidates) { storage = .engine(candidates) }
    init(_ candidates: [Candidate]) { storage = .list(candidates) }

    public var startIndex: Int { 0 }
    public var endIndex: Int {
        switch storage {
        case .engine(let candidates): candidates.count
        case .list(let candidates): candidates.count
        }
    }

    public subscript(i: Int) -> Choice { Choice(candidate(i)) }

    func candidate(_ i: Int) -> Candidate {
        switch storage {
        case .engine(let candidates): candidates[i]
        case .list(let candidates): candidates[i]
        }
    }
}
