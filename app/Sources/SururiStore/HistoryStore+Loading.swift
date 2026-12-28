import Foundation
import SururiEngine

/// Opening what is on disk. On the queue.
extension HistoryStore {
    /// How many seconds the store waits.
    struct Patience {
        /// For another process that has the history. An update has told it to end.
        var usual = 3.0
        /// The same before this process ends, when there will be no other time to save. The other one may
        /// take as long as this one before it gives up, and loading and saving must still fit in.
        var last = 15.0
        /// Until it tries again, for the first time, what it could not save or remove, though nobody types.
        var retry = 60.0
        /// Until it sees whether the limits are due, though nobody types.
        var limits = 3600.0
    }

    /// The first time waits that long. What did not work is tried again later, but not all the time. A
    /// key that cannot be read may make the system ask the person, so that waits until they want to see
    /// the history.
    func ensureLoaded(isWanted: Bool = false, patience seconds: Double = 0) {
        if disk.loaded {
            switch disk.problem {
            case nil: return
            case .taken: break
            case .failed: guard mayTryAgain else { return }
            case .unreadable, .locked: guard isWanted, mayTryAgain else { return }
            }
        }
        do {
            try load(patience: disk.loaded ? seconds : max(seconds, patience.usual))
            disk.problem = nil
        } catch {
            disk.problem = error as? StoreError ?? .failed
        }
        disk.lastTry = now()
        disk.loaded = true
        save()
        if live.handedCount >= Self.mergeAt { live.merge() }
        applyLimits()
        report()
    }

    var mayTryAgain: Bool { disk.lastTry.map { now() &- $0 >= 60 } ?? true }

    /// Makes the directory and keeps others away from it.
    func takeDirectory(patience: Double) throws {
        guard disk.lock == nil else { return }
        try prepareDirectory()
        disk.lock = try Lock(directory, patience: patience)
    }

    private func load(patience: Double) throws {
        try takeDirectory(patience: patience)
        guard let current = try Files.map(currentURL) else { return try startAnew() }
        guard let id = Hex.id(String(decoding: current, as: UTF8.self)) else { throw StoreError.unreadable }
        guard let key = try keys.keys().first(where: { $0.id == id }) else {
            throw try keys.ids().contains(id) ? StoreError.locked : .unreadable
        }
        var index = IndexBuilder()
        let (generation, damaged) = try Generation.load(directory, key: key, into: &index)
        disk.generation = generation
        disk.damaged = damaged
        // What has come in the meantime goes behind it. That is all that the queue has seen.
        index.add(disk.unsaved[...])
        live.replaceMain(index.finish(), removes: false)
        var numbers = Renumbering(from: generation.end)
        numbers.keep(0..<UInt64(disk.unsavedCount))
        disk.renumberings.append(numbers)
        // What a crash during a rewrite has left.
        try? FileManager.default.removeItem(at: currentURL.appendingPathExtension("tmp"))
        try? FileManager.default.removeItem(
            at: Generation.journalURL(Generation.directory(directory, id)).appendingPathExtension("tmp"))
        // Whatever is not the current one is a rewrite that did not finish, or what one has replaced. That
        // goes for a key that cannot be read too: what it opens has been deleted.
        guard let ids = try? generationIDs() else { return }
        discard(Set(ids).subtracting([id]))
    }

    func generationIDs() throws -> [[UInt8]] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).compactMap { Hex.id($0) }
    }

    /// Without `current` there is no history, and at most the rest of a first start or of deleting
    /// everything that did not finish. But if there are records and the key to read them, `current` has
    /// been lost. A key without a folder stays: somebody may have moved the folder away, and move it back.
    private func startAnew() throws {
        let stored = try keys.ids()
        let ids = try generationIDs()
        for id in ids where stored.contains(id) {
            let files = Generation.directory(directory, id)
            if let history = try Files.map(Generation.historyURL(files)), history.count > Format.historyHeader,
               Frame(history, at: Format.historyHeader)?.end != history.count {
                throw StoreError.unreadable
            }
            if let journal = try Files.map(Generation.journalURL(files)), journal.count > Format.journalHeader {
                throw StoreError.unreadable
            }
        }
        discard(ids)
    }
}
