import SururiEngine

/// Builds an index of many rows a portion at a time, so that only one portion is in memory.
struct IndexBuilder {
    private static let portion = 8 << 20

    private var index = HistoryIndex.empty
    private var rows: [UInt8] = []

    mutating func add(_ more: ArraySlice<UInt8>) {
        rows += more
        if rows.count >= Self.portion { build() }
    }

    mutating func finish() -> HistoryIndex {
        build()
        rows = []
        return index
    }

    private mutating func build() {
        guard !rows.isEmpty else { return }
        // The rows have been checked. If the engine fails all the same, predictions lack them.
        if let next = try? index.adding(rows) { index = next }
        rows.removeAll(keepingCapacity: true)
    }
}
