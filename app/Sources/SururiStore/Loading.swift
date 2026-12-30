import Foundation
import SururiEngine

/// Reading a generation from disk, block by block, into an index.
extension Generation {
    /// `index` receives the rows in the order of their numbers. `damaged` counts the blocks,
    /// entries and holes in the numbering that were met.
    static func load(_ root: URL, key: DataKey, into index: inout IndexBuilder) throws -> (Generation, damaged: Int) {
        let directory = directory(root, key.id)
        guard let data = try Files.map(historyURL(directory)) else { throw StoreError.unreadable }
        let journalData = try Files.map(journalURL(directory)) ?? Data()

        let scanned = Frame.scan(data, key)
        var damaged = scanned.skipped
        // What is sealed names the format and the key too, so a damaged start says nothing about it.
        if !data.starts(with: Format.historyMagic + key.id) {
            guard scanned.frames.contains(where: { $0.open(data, key) != nil }) else { throw StoreError.unreadable }
            damaged += 1
        }
        var frames = scanned.frames
        var dictionary: [UInt8]?
        if frames.first?.kind == .dictionary { dictionary = frames.removeFirst().open(data, key) }
        if dictionary == nil { damaged += 1 }
        damaged += frames.count { $0.kind != .block }
        frames = frames.filter { $0.kind == .block }
        // Blocks in another order than their numbers have been moved around.
        damaged += zip(frames, frames.dropFirst()).count { $0.first > $1.first }
        frames.sort { $0.first < $1.first }

        // If nothing at all can be opened, more is wrong than a damaged place, and the files stay as they are.
        if dictionary == nil, !frames.contains(where: { $0.open(data, key) != nil }),
           JournalEntry.first(journalData, key, behind: 0) == nil {
            throw StoreError.unreadable
        }

        var generation = try Generation(
            key: key, directory: directory, dictionary: dictionary ?? [], historySize: data.count)
        if scanned.end < data.count { try generation.truncateHistory(to: scanned.end) }

        var end: UInt64 = 0
        /// Numbers of blocks that could not be read, which explain holes.
        var failed: [UInt64] = []
        let words = generation.dictionary
        // One after the other: unpacking takes a small part of the time that the index does, and every
        // thread would leave memory behind that the allocator does not give back.
        for frame in frames {
            guard let rows = rows(frame, data, key, words) else {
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

    /// The rows of a frame, or nil if it cannot be read.
    static func rows(_ frame: Frame, _ data: Data, _ key: DataKey, _ dictionary: [UInt8]) -> [UInt8]? {
        guard let block = frame.open(data, key),
              let rows = try? HistoryRows.unpack(block, dictionary: dictionary),
              (try? HistoryRows.count(rows)) == frame.records
        else { return nil }
        return rows
    }

    /// Reads the journal and, where the file does not match what was taken from it, writes it anew.
    /// `first` is the number that its first entry has.
    private mutating func loadJournal(_ data: Data, end: UInt64) throws -> (damaged: Int, first: UInt64?) {
        guard data.count >= Format.journalHeader else {
            try replaceJournal([], first: end)
            return (1, nil)
        }
        var at = Format.journalHeader
        // The start is not sealed, so it may be wrong. The first number is nearly always the one
        // behind the last block.
        let stated = Format.u64(data, Format.historyHeader)
        let isWhole = data.starts(with: Format.journalMagic + key.id) && stated < Format.maxNumber
        let read = JournalEntry.first(data, key, behind: end)
        if read == nil, !isWhole, data.count > at { throw StoreError.unreadable }
        let first = read?.number ?? (isWhole ? stated : end)
        /// The file holds something that is not taken over.
        var stale = !isWhole || first != stated
        var damaged = stale ? 1 : 0

        var rows: [UInt8] = []
        var count = 0
        var number = first
        var firstKept: UInt64?
        var known = read?.entry
        while at < data.count {
            guard let entry = known ?? JournalEntry.next(data, from: at, key, number: number) else {
                stale = true
                // Nothing more can be read. What a torn write has left is no damage.
                while let next = JournalEntry.end(data, at: at) {
                    if number >= end { damaged += 1 }
                    (at, number) = (next, number + 1)
                }
                if number >= end, JournalEntry.isDamaged(data, at: at) { damaged += 1 }
                break
            }
            known = nil
            if entry.start > at { stale = true }
            // What is in a block already is not lost.
            let lost = entry.number > max(number, end) ? Int(entry.number - max(number, end)) : 0
            damaged += lost
            (at, number) = (entry.end, entry.number + 1)
            // Already in a block: the journal was not replaced after writing it.
            if entry.number < end {
                stale = true
                continue
            }
            var row = entry.row
            if lost > 0 { row[Rows.flagsAt] &= ~Rows.continues }
            if firstKept == nil { firstKept = entry.number }
            rows += row
            count += 1
        }

        if stale || (count == 0 && first < end) {
            try replaceJournal(rows, first: max(end, firstKept ?? number))
        } else {
            adopt(rows: rows, count: count, first: max(end, first), size: data.count)
        }
        return (damaged, first)
    }
}
