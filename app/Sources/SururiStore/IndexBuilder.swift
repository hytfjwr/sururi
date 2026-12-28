import SururiEngine

/// Builds an index of many rows a portion at a time, so that only one portion is in memory.
struct IndexBuilder {
    private var index = HistoryIndex.empty
    private var rows: [UInt8] = []

    /// What the engine needs on the way grows with the portion, and the allocator keeps it for as long as the
    /// process lives. Each portion makes a new index, so a large index takes larger ones.
    private var portion: Int { min(max(index.size / 64, 1 << 14), 1 << 18) }

    mutating func add(_ more: ArraySlice<UInt8>) {
        rows += more
        if rows.count >= portion { build() }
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
