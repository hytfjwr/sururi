import Foundation

/// Putting added rows on disk, and what follows from there being more of them. On the queue.
extension HistoryStore {
    /// Record counts at which the compression dictionary is chosen anew from the history itself.
    private static let refreshAt = [5000, 50000]
    private static let day: UInt32 = 86400

    var currentURL: URL { directory.appending(path: "current") }

    func take(_ rows: [UInt8], records: Int) {
        let before = disk.count
        disk.unsaved += rows
        disk.unsavedCount += records
        live.hand(bytes: rows.count, records: records)
        // Loading writes them.
        guard disk.loaded else { return }
        save()
        if live.handedCount >= Self.mergeAt { live.merge() }
        let passed = Self.refreshAt.contains { before < $0 && disk.count >= $0 }
        // A rewrite gives up what is damaged, so none happens for the dictionary's sake alone.
        if passed, disk.problem == nil, disk.damaged == 0 {
            try? rewrite { _, _, _ in true }
        }
        if now() &- disk.limitsApplied >= Self.day { applyLimits() }
        report()
    }

    /// Appends what is not written yet, and makes blocks when there is enough.
    func save() {
        guard disk.loaded, disk.problem == nil, !disk.unsaved.isEmpty else { return }
        do {
            var generation: Generation
            if let open = disk.generation {
                generation = open
            } else {
                generation = try firstGeneration()
            }
            // Taken out while it changes, so that its rows are not copied.
            disk.generation = nil
            defer { disk.generation = generation }
            try generation.append(disk.unsaved)
            disk.unsaved = []
            disk.unsavedCount = 0
            scheduleSync()
            try generation.pack()
            disk.saveFailed = false
        } catch {
            disk.saveFailed = true
        }
    }

    private func firstGeneration() throws -> Generation {
        try prepareDirectory()
        let key = try keys.create()
        do {
            let generation = try Generation.create(directory, key: key, dictionary: seed)
            try makeCurrent(key.id)
            return generation
        } catch {
            discard(key.id)
            throw error
        }
    }

    /// From here on the files of this key are the history.
    func makeCurrent(_ id: [UInt8]) throws {
        try Files.replace(currentURL, with: Array(Hex.string(id).utf8))
    }

    /// Removes the files and the key of a generation. What fails is tried again after loading.
    func discard(_ id: [UInt8]) {
        try? FileManager.default.removeItem(at: Generation.directory(directory, id))
        try? keys.remove(id)
    }

    func prepareDirectory() throws {
        try Files.makeDirectory(directory)
        try Files.excludeFromBackup(directory)
    }

    /// Makes the journal last, at most once a second.
    private func scheduleSync() {
        guard !disk.syncScheduled else { return }
        disk.syncScheduled = true
        queue.asyncAfter(deadline: .now() + 1) {
            self.disk.syncScheduled = false
            try? self.disk.generation?.syncJournal()
        }
    }

    /// Rewrites without what is over the limits, if that is enough to be worth it.
    func applyLimits() {
        guard disk.loaded, disk.problem == nil else { return }
        let time = now()
        disk.limitsApplied = time
        let limits = limits
        var excess = 0
        var due = false
        if let count = limits.count {
            excess = max(0, disk.count - max(0, count))
            // At least 1,000 records or 1% too many.
            due = excess >= 1000 || excess > (max(count, 1) - 1) / 100
        }
        var cutoff: UInt32 = 0
        if let seconds = limits.seconds {
            cutoff = UInt32(clamping: Int(time) - max(0, seconds))
            var rows = disk.unsaved
            rows += disk.generation?.journalRows ?? []
            if disk.generation?.blocks.contains(where: { $0.oldest < cutoff }) == true
                || Rows.records(rows).contains(where: { $0.time < cutoff }) {
                due = true
            }
        }
        guard due else { return }
        // If it fails, the old files stay and the next time tries again.
        try? rewrite { ordinal, _, time in ordinal >= excess && time >= cutoff }
    }
}
