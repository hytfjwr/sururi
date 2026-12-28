import Foundation
import SururiEngine

/// Deleting. All of it rewrites what stays under a new key and drops the old one.
extension HistoryStore {
    /// Deletes the records that the sentence had when it was found, and no others: what has gone on
    /// from it since stays. If they are gone already, nothing happens.
    public func delete(_ sentence: Sentence) async throws {
        try await onQueue {
            try self.requireHistory()
            let numbers = self.numbers(of: sentence)
            guard !numbers.isEmpty else { return }
            try self.rewrite { _, number, _ in !numbers.contains(number) }
        }
    }

    /// The numbers that the records of a sentence have now, without those that are gone.
    private func numbers(of sentence: Sentence) -> Set<UInt64> {
        let numbers = (sentence.first..<sentence.first + UInt64(sentence.count)).compactMap { first in
            disk.renumberings.dropFirst(sentence.epoch).reduce(first as UInt64?) { number, next in
                number.flatMap { next.number(of: $0) }
            }
        }
        return Set(numbers)
    }

    /// Deletes the records of a period, both ends included.
    public func delete(from: UInt32, through: UInt32) async throws {
        guard from <= through else { return }
        try await onQueue {
            try self.requireHistory()
            guard try self.snapshot().hasRecords(in: from...through) else { return }
            try self.rewrite { _, _, time in !(from...through).contains(time) }
        }
    }

    /// Deletes every file and key. Also the way out of `.unreadable`. If it throws, nothing has
    /// changed. Otherwise the history is empty, even if `hasLeftovers` says that something remains.
    public func deleteAll() async throws {
        try await onQueue {
            try self.takeDirectory(patience: 0)
            // Without this file the others are no history, whatever becomes of them.
            try Files.remove(self.currentURL)
            // The folders have the names of their keys. A key without one has never been used.
            let stored = (try? self.keys.ids()) ?? []
            let old = self.disk
            self.disk = Disk()
            self.disk.lock = old.lock
            self.disk.loaded = true
            self.disk.retryScheduled = old.retryScheduled
            self.disk.leftovers = old.leftovers
            self.disk.renumberings = old.renumberings + [Renumbering()]
            self.live.replaceMain(.empty, removes: true)
            self.discard(stored + ((try? self.generationIDs()) ?? []))
            let kept = Set(self.disk.leftovers.map(Hex.string))
            for name in (try? FileManager.default.contentsOfDirectory(atPath: self.directory.path)) ?? []
            where !kept.contains(name) {
                try? FileManager.default.removeItem(at: self.directory.appending(path: name))
            }
            Files.syncDirectory(self.directory)
            self.report()
        }
    }

    private func requireHistory() throws {
        ensureLoaded()
        if let problem = disk.problem { throw problem }
    }
}

extension Snapshot {
    func hasRecords(in period: ClosedRange<UInt32>) throws -> Bool {
        if Rows.records(tail).contains(where: { period.contains($0.time) }) { return true }
        for block in blocks where block.oldest <= period.upperBound && block.newest >= period.lowerBound {
            guard let rows = rows(block) else { throw StoreError.failed }
            if Rows.records(rows).contains(where: { period.contains($0.time) }) { return true }
        }
        return false
    }
}
