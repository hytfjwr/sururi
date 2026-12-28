import Foundation

/// Putting added rows on disk, and what follows from there being more of them. On the queue.
extension HistoryStore {
    /// Record counts at which the compression dictionary is chosen anew from the history itself.
    private static let refreshAt = [5000, 50000]
    private static let hour: UInt32 = 3600

    var currentURL: URL { directory.appending(path: "current") }

    func take(_ rows: [UInt8], records: Int) {
        // What did not work before may work now.
        if disk.loaded { ensureLoaded() }
        let before = disk.count
        let start = disk.unsaved.count
        disk.unsaved += rows
        disk.unsavedCount += records
        if disk.isCut {
            disk.unsaved[start + Rows.flagsAt] &= ~Rows.continues
            disk.isCut = false
        }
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
        applyLimitsDaily()
        report()
    }

    /// What could not be saved or removed does not wait until somebody types again, but twice as long each
    /// time, up to an hour. If the key of the history cannot be read, saving has to wait for the person:
    /// the system may ask them about it.
    func retryLater() {
        let maySave = !disk.unsaved.isEmpty && disk.problem != .unreadable && disk.problem != .locked
        guard maySave || !disk.leftovers.isEmpty else { return disk.retries = 0 }
        guard !disk.retryScheduled else { return }
        disk.retryScheduled = true
        let pause = patience.retry * Double(1 << min(disk.retries, 6))
        disk.retries += 1
        queue.asyncAfter(deadline: .now() + pause) { [weak self] in
            guard let self else { return }
            self.disk.retryScheduled = false
            self.ensureLoaded()
            self.save()
            self.removeLeftovers()
            self.report()
        }
    }

    private func applyLimitsDaily() {
        if now() &- disk.limitsApplied >= 24 * Self.hour { applyLimits() }
    }

    /// Nobody may type for weeks, and what is too old by then goes all the same. The time that the Mac
    /// sleeps counts too.
    func watchLimits() {
        queue.asyncAfter(wallDeadline: .now() + patience.limits) { [weak self] in
            guard let self else { return }
            self.applyLimitsDaily()
            self.report()
            self.watchLimits()
        }
    }

    /// Appends what is not written yet, and makes blocks when there is enough.
    func save() {
        guard disk.loaded, disk.problem == nil, !disk.unsaved.isEmpty else { return }
        // Making a key may make the system ask the person, so that is not done with every record.
        if disk.generation == nil, disk.saveFailed, !mayTryAgain { return }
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
        disk.lastTry = now()
        try prepareDirectory()
        let key = try keys.create()
        do {
            let generation = try Generation.create(directory, key: key, dictionary: seed)
            try makeCurrent(key.id)
            return generation
        } catch {
            discard([key.id])
            throw error
        }
    }

    /// From here on the files of this key are the history.
    func makeCurrent(_ id: [UInt8]) throws {
        try Files.replace(currentURL, with: Array(Hex.string(id).utf8))
    }

    /// Removes keys, each with its files.
    func discard(_ ids: some Sequence<[UInt8]>) {
        disk.leftovers.formUnion(ids)
        removeLeftovers()
    }

    /// The key goes first: without it the files say nothing. What fails is tried again later. As long as
    /// a key is there, its folder stays, empty, to tell the next process that the key has to go.
    func removeLeftovers() {
        guard !disk.leftovers.isEmpty else { return }
        let manager = FileManager.default
        for id in disk.leftovers {
            let folder = Generation.directory(directory, id)
            if (try? keys.remove(id)) != nil {
                try? manager.removeItem(at: folder)
                if !manager.fileExists(atPath: folder.path) { disk.leftovers.remove(id) }
            } else if let names = try? manager.contentsOfDirectory(atPath: folder.path) {
                for name in names { try? manager.removeItem(at: folder.appending(path: name)) }
            } else {
                try? Files.makeDirectory(folder)
            }
        }
        Files.syncDirectory(directory)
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

    /// Rewrites without what is over the limits. When the person has set them, all of it goes. Later
    /// some records too many are left until it is worth it.
    func applyLimits() {
        guard disk.loaded, disk.problem == nil else { return }
        let time = now()
        let areNew = disk.limitsAreNew
        let limits = limits
        var excess = 0
        var due = false
        if let count = limits.count {
            excess = max(0, disk.count - max(0, count))
            // At least 1,000 records or 1% too many.
            due = excess >= 1000 || excess > (max(count, 1) - 1) / 100 || areNew && excess > 0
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
        do {
            if due { try rewrite { ordinal, _, time in ordinal >= excess && time >= cutoff } }
            disk.limitsFailed = false
            disk.limitsAreNew = false
            disk.limitsApplied = time
        } catch {
            // The old files stay. A rewrite takes a while, so not every record tries it again.
            disk.limitsFailed = true
            disk.limitsApplied = time &- 23 * Self.hour
        }
    }
}
