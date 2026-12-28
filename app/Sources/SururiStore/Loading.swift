import Foundation
import SururiEngine

/// Reading a generation from disk, block by block, into an index.
extension Generation {
    /// How many blocks are unpacked side by side: about 8 MiB of rows.
    private static let wave = 128

    /// `index` receives the rows in the order of their numbers. `damaged` counts the blocks,
    /// entries and holes in the numbering that were met.
    static func load(_ root: URL, key: DataKey, into index: inout IndexBuilder) throws -> (Generation, damaged: Int) {
        let directory = directory(root, key.id)
        guard let data = try Files.map(historyURL(directory)), data.starts(with: Format.historyMagic + key.id) else {
            throw StoreError.unreadable
        }
        let journalData = try Files.map(journalURL(directory)) ?? Data()
        if journalData.count >= Format.historyHeader, !journalData.starts(with: Format.journalMagic + key.id) {
            throw StoreError.unreadable
        }

        let scanned = Frame.scan(data, key)
        var damaged = scanned.skipped
        var frames = scanned.frames
        var dictionary: [UInt8]?
        if frames.first?.kind == .dictionary { dictionary = frames.removeFirst().open(data, key) }
        if dictionary == nil { damaged += 1 }
        damaged += frames.count { $0.kind != .block }
        frames = frames.filter { $0.kind == .block }
        // Blocks in another order than their numbers have been moved around.
        damaged += zip(frames, frames.dropFirst()).count { $0.first > $1.first }
        frames.sort { $0.first < $1.first }

        var generation = try Generation(
            key: key, directory: directory, dictionary: dictionary ?? [], historySize: data.count)
        if scanned.end < data.count { try generation.truncateHistory(to: scanned.end) }

        var end: UInt64 = 0
        /// Numbers of blocks that could not be read, which explain holes.
        var failed: [UInt64] = []
        let words = generation.dictionary
        for start in stride(from: 0, to: frames.count, by: wave) {
            let some = Array(frames[start..<min(start + wave, frames.count)])
            for (frame, rows) in zip(some, unpack(some, data, key, words)) {
                guard let rows else {
                    damaged += 1
                    failed.append(frame.first)
                    continue
                }
                // A block that repeats records must not double them.
                if frame.first < end {
                    damaged += 1
                    continue
                }
                if isHole(end, frame.first, failed) { damaged += 1 }
                end = frame.first + UInt64(frame.records)
                generation.blocks.append(Block(frame, Rows.records(rows)))
                index.add(rows[...])
            }
        }

        let journal = try generation.loadJournal(journalData, end: end)
        damaged += journal.damaged
        if let next = journal.first, isHole(end, next, failed) { damaged += 1 }
        index.add(generation.journalRows[...])
        return (generation, damaged)
    }

    /// Whether records are missing between `end` and `next` and no unreadable block accounts for it.
    private static func isHole(_ end: UInt64, _ next: UInt64, _ failed: [UInt64]) -> Bool {
        next > end && !failed.contains { $0 >= end && $0 < next }
    }

    /// The rows of each frame, or nil where one cannot be read.
    static func unpack(_ frames: [Frame], _ data: Data, _ key: DataKey, _ dictionary: [UInt8]) -> [[UInt8]?] {
        var results = [[UInt8]?](repeating: nil, count: frames.count)
        results.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let out = buffer
            DispatchQueue.concurrentPerform(iterations: frames.count) { i in
                // Each iteration writes its own element.
                out[i] = rows(frames[i], data, key, dictionary)
            }
        }
        return results
    }

    static func rows(_ frame: Frame, _ data: Data, _ key: DataKey, _ dictionary: [UInt8]) -> [UInt8]? {
        guard let block = frame.open(data, key),
              let rows = try? HistoryRows.unpack(block, dictionary: dictionary),
              (try? HistoryRows.count(rows)) == frame.records
        else { return nil }
        return rows
    }

    /// Reads the journal and, where the file does not match what was taken from it, writes it anew.
    /// `first` is where the file says that it starts.
    private mutating func loadJournal(_ data: Data, end: UInt64) throws -> (damaged: Int, first: UInt64?) {
        guard data.count >= Format.journalHeader else {
            try replaceJournal([], first: end)
            return (1, nil)
        }
        var damaged = 0
        let first = Format.u64(data, Format.historyHeader)
        guard first < Format.maxNumber else { throw StoreError.unreadable }

        var rows: [UInt8] = []
        var count = 0
        var number = first
        var firstKept: UInt64?
        var at = Format.journalHeader
        /// The file holds something that is not taken over.
        var stale = false
        var broken = false
        while at + 4 <= data.count {
            let length = Int(Format.u32(data, at))
            guard length >= Format.sealOverhead, length <= Format.maxEntry, at + 4 + length <= data.count else { break }
            let base = data.startIndex + at + 4
            var row = Format.open(data[base..<base + length], key, authenticating: Format.entryAAD(key, number))
            at += 4 + length
            defer { number += 1 }
            // Already in a block: the journal was not replaced after writing it.
            if number < end {
                stale = true
                continue
            }
            if let bytes = row, (try? HistoryRows.count(bytes)) != 1 { row = nil }
            guard var bytes = row else {
                damaged += 1
                stale = true
                broken = true
                continue
            }
            if broken { bytes[Rows.flagsAt] &= ~Rows.continues }
            broken = false
            if firstKept == nil { firstKept = number }
            rows += bytes
            count += 1
        }
        if at < data.count { stale = true }

        if stale || (count == 0 && first < end) {
            try replaceJournal(rows, first: max(end, firstKept ?? number))
        } else {
            adopt(rows: rows, count: count, first: max(end, first), size: data.count)
        }
        return (damaged, first)
    }
}
