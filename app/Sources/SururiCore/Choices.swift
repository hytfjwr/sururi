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
    /// More choices, and where they stand among the others.
    private var added: [Candidate] = []
    private var place = 0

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

    /// Adds those that are not there yet, the first at `place`.
    mutating func add(_ candidates: [Candidate], at place: Int) {
        let texts = Set((0..<stored).map { candidate($0).text })
        added = candidates.filter { !texts.contains($0.text) }
        self.place = Swift.min(place, stored)
    }

    func candidate(_ i: Int) -> Candidate {
        if i >= place && i < place + added.count { return added[i - place] }
        let i = i < place ? i : i - added.count
        return switch storage {
        case .engine(let candidates): candidates[i]
        case .list(let candidates): candidates[i]
        }
    }
}
