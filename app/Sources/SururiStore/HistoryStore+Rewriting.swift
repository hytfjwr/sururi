import Foundation
import SururiEngine

/// The one way records leave the history, and the compression dictionary changes: what stays is
/// written under a new key, and the old files and key are removed. On the queue.
extension HistoryStore {
    /// Says whether to keep the record at this position (0 is the oldest), number and time.
    typealias Keep = (_ position: Int, _ number: UInt64, _ time: UInt32) -> Bool

    /// The most recent rows that a compression dictionary is chosen from.
    private static let sampleBytes = 1 << 19
    private static let sampleRecords = 1000
    private static let dictionaryBytes = 32768

    func snapshot() throws -> Snapshot {
        var snapshot = Snapshot()
        if let generation = disk.generation {
            guard let data = try Files.map(Generation.historyURL(generation.directory)) else { throw StoreError.failed }
            snapshot.data = data
            snapshot.key = generation.key
            snapshot.dictionary = generation.dictionary
            snapshot.blocks = generation.blocks
            snapshot.tail = generation.journalRows
            snapshot.tailFirst = generation.journalFirst
        }
        snapshot.tail += disk.unsaved
        snapshot.epoch = disk.renumberings.count
        return snapshot
    }

    func rewrite(keep: Keep) throws {
        let old = try snapshot()
        var index = IndexBuilder()
        var numbers = Renumbering()
        var broken = false
        guard disk.generation != nil else {
            // Nothing is on disk yet: only the rows in memory change.
            var kept: [UInt8] = []
            var position = 0
            Self.filter(
                old.tail, from: old.tailFirst, position: &position, broken: &broken, keep: keep, into: &kept, &numbers)
            index.add(kept[...])
            disk.unsaved = kept
            disk.unsavedCount = Rows.records(kept).count
            disk.isCut = disk.isCut || broken
            disk.renumberings.append(numbers)
            live.replaceMain(index.finish(), dropHanded: true)
            report()
            return
        }

        let key = try keys.create()
        let generation: Generation
        do {
            generation = try write(old, keep: keep, key: key, index: &index, &numbers, &broken)
            try makeCurrent(key.id)
        } catch {
            discard([key.id])
            throw error
        }
        disk.generation = generation
        disk.unsaved = []
        disk.unsavedCount = 0
        disk.isCut = disk.isCut || broken
        disk.damaged = 0
        disk.saveFailed = false
        disk.renumberings.append(numbers)
        if let key = old.key { discard([key.id]) }
        live.replaceMain(index.finish(), dropHanded: true)
        report()
    }

    /// New files with the records that stay. The newest sentence goes to the journal, so that
    /// records that carry it on stay in one piece with it. `broken` says in the end that the newest
    /// record is not among them.
    private func write(
        _ old: Snapshot, keep: Keep, key: DataKey, index: inout IndexBuilder, _ numbers: inout Renumbering,
        _ broken: inout Bool
    ) throws -> Generation {
        let words = try chooseDictionary(old, keep: keep)
        var generation = try Generation.create(directory, key: key, dictionary: words)
        var rows: [UInt8] = []
        var written: UInt64 = 0
        var position = 0
        var next: UInt64 = 0

        func writeBlock(_ length: Int) throws {
            try generation.writeBlock(Array(rows[..<length]), first: written)
            written += UInt64(generation.blocks[generation.blocks.count - 1].frame.records)
            rows.removeFirst(length)
        }

        for i in 0...old.blocks.count {
            let (part, first) = try old.part(i)
            if first != next { broken = true }
            let kept = rows.count
            next = first + UInt64(
                Self.filter(
                    part, from: first, position: &position, broken: &broken, keep: keep, into: &rows, &numbers))
            index.add(rows[kept...])
            while rows.count >= Generation.blockSize * 2 {
                try writeBlock(Rows.cut(rows, from: 0, target: Generation.blockSize))
            }
        }
        while rows.count >= Generation.blockSize {
            let length = Rows.cut(rows, from: 0, target: Generation.blockSize)
            if length == rows.count { break }
            try writeBlock(length)
        }
        let last = Rows.lastSentenceStart(rows)
        if last > 0 { try writeBlock(last) }
        try generation.syncHistory()
        try generation.replaceJournal(rows, first: written)
        return generation
    }

    /// Appends the records that stay to `out` and their numbers to `numbers`, and returns how many
    /// there were in all. `broken` says that the record before is gone, so the next cannot carry it on.
    @discardableResult
    private static func filter(
        _ rows: [UInt8], from first: UInt64, position: inout Int, broken: inout Bool, keep: Keep, into out: inout [UInt8],
        _ numbers: inout Renumbering
    ) -> Int {
        let records = Rows.records(rows)
        for (i, record) in records.enumerated() {
            if keep(position, first + UInt64(i), record.time) {
                let at = out.count
                out += rows[record.range]
                numbers.keep(first + UInt64(i)..<first + UInt64(i) + 1)
                if broken { out[at + Rows.flagsAt] &= ~Rows.continues }
                broken = false
            } else {
                broken = true
            }
            position += 1
        }
        return records.count
    }

    private func chooseDictionary(_ old: Snapshot, keep: Keep) throws -> [UInt8] {
        var parts: [[UInt8]] = []
        var bytes = 0
        var count = 0
        var end = old.blocks.reduce(Rows.records(old.tail).count) { $0 + $1.frame.records }
        for i in (0...old.blocks.count).reversed() {
            let (rows, first) = try old.part(i)
            let records = Rows.records(rows)
            end -= records.count
            var kept: [UInt8] = []
            for (j, record) in records.enumerated() where keep(end + j, first + UInt64(j), record.time) {
                kept += rows[record.range]
                count += 1
            }
            parts.append(kept)
            bytes += kept.count
            if bytes >= Self.sampleBytes, count >= Self.sampleRecords { break }
        }
        guard count >= Self.sampleRecords else { return seed }
        var sample: [UInt8] = []
        sample.reserveCapacity(bytes)
        for part in parts.reversed() { sample += part }
        if sample.count > Self.sampleBytes {
            let over = sample.count - Self.sampleBytes
            let start = Rows.records(sample).first { $0.range.lowerBound >= over }?.range.lowerBound ?? 0
            sample.removeFirst(start)
        }
        return try HistoryRows.chooseDictionary(sample, limit: Self.dictionaryBytes)
    }
}

extension Snapshot {
    /// The rows of block `i`, or of the tail behind the last block, and the number of the first. A
    /// block that could be read before and now cannot stops the rewrite: nothing may be lost.
    func part(_ i: Int) throws -> (rows: [UInt8], first: UInt64) {
        guard i < blocks.count else { return (tail, tailFirst) }
        guard let rows = rows(blocks[i]) else { throw StoreError.failed }
        return (rows, blocks[i].frame.first)
    }
}
