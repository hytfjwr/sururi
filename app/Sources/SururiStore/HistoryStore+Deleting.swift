import Foundation
import SururiEngine

/// Deleting. All of it rewrites what stays under a new key and drops the old one.
extension HistoryStore {
    public func delete(_ sentence: Sentence) async throws {
        try await onQueue {
            try self.requireHistory()
            let snapshot = try self.snapshot()
            var first = sentence.first
            if sentence.generation != snapshot.id {
                // Rewritten since it was found: it has another number now.
                guard let found = try snapshot.locate(sentence) else { return }
                first = found
            }
            let numbers = first..<first + UInt64(sentence.count)
            guard numbers.lowerBound < snapshot.end else { return }
            try self.rewrite { _, number, _ in !numbers.contains(number) }
        }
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

    /// Deletes every file and key. Also the way out of `.unreadable`.
    public func deleteAll() async throws {
        try await onQueue {
            // Keys first: without them the files say nothing, whether or not they go.
            for id in try self.keys.ids() { try self.keys.remove(id) }
            if FileManager.default.fileExists(atPath: self.directory.path) {
                for url in try FileManager.default.contentsOfDirectory(
                    at: self.directory, includingPropertiesForKeys: nil) {
                    try FileManager.default.removeItem(at: url)
                }
            }
            self.disk = Disk()
            self.disk.loaded = true
            self.live.replaceMain(.empty, dropHanded: true)
            self.report()
        }
    }

    private func requireHistory() throws {
        ensureLoaded()
        if let problem = disk.problem { throw problem == .unreadable ? StoreError.unreadable : StoreError.failed }
    }
}

extension Snapshot {
    /// The number behind the last record.
    var end: UInt64 { tail.isEmpty ? tailFirst : tailFirst + UInt64(Rows.records(tail).count) }

    /// Where a sentence that was found in other files is now.
    func locate(_ sentence: Sentence) throws -> UInt64? {
        let matches = try search(SearchQuery(containing: sentence.text), limit: .max).sentences
            .filter { $0.time == sentence.time && $0.text.hasPrefix(sentence.text) }
        func distance(_ other: Sentence) -> UInt64 {
            max(other.first, sentence.first) - min(other.first, sentence.first)
        }
        let exact = matches.filter { $0.text == sentence.text }
        return (exact.isEmpty ? matches : exact).min { distance($0) < distance($1) }?.first
    }

    func hasRecords(in period: ClosedRange<UInt32>) throws -> Bool {
        if Rows.records(tail).contains(where: { period.contains($0.time) }) { return true }
        for block in blocks where block.oldest <= period.upperBound && block.newest >= period.lowerBound {
            guard let rows = rows(block) else { throw StoreError.failed }
            if Rows.records(rows).contains(where: { period.contains($0.time) }) { return true }
        }
        return false
    }
}
