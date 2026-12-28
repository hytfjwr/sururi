/// New numbers for the records. Those that stay follow each other, in the order they had.
struct Renumbering: Sendable {
    /// Records that also followed each other before, by their old numbers, and the new number of the
    /// first.
    private var runs: [(old: Range<UInt64>, new: UInt64)] = []
    private var next: UInt64

    init(from first: UInt64 = 0) { next = first }

    /// Records that stay. Called in the order of their numbers.
    mutating func keep(_ numbers: Range<UInt64>) {
        if let last = runs.last, last.old.upperBound == numbers.lowerBound {
            runs[runs.count - 1].old = last.old.lowerBound..<numbers.upperBound
        } else {
            runs.append((numbers, next))
        }
        next += UInt64(numbers.count)
    }

    /// The new number of a record, or nil if it is gone.
    func number(of old: UInt64) -> UInt64? {
        runs.first { $0.old.contains(old) }.map { $0.new + (old - $0.old.lowerBound) }
    }
}
