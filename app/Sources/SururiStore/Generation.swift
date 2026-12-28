import Foundation
import SururiEngine

/// A block of the history file, as far as it is known after it has been read once.
struct Block: Sendable {
    var frame: Frame
    var oldest: UInt32
    var newest: UInt32

    init(_ frame: Frame, _ records: [Rows.Record]) {
        self.frame = frame
        oldest = records.reduce(.max) { min($0, $1.time) }
        newest = records.reduce(0) { max($0, $1.time) }
    }
}

/// The files of one key, open for adding records. Used on the store's queue only.
struct Generation {
    /// Raw rows that the journal holds before they become a block.
    static let blockSize = 1 << 16

    let key: DataKey
    let directory: URL
    /// Empty if there is none or it is damaged. Blocks written then go without.
    var dictionary: [UInt8]
    var blocks: [Block] = []
    private let history: File
    private(set) var historySize: Int

    private var journal: File
    private(set) var journalSize: Int
    /// The records of the journal. They are numbered from `journalFirst` on without gaps.
    private(set) var journalRows: [UInt8] = []
    private(set) var journalCount = 0
    private(set) var journalFirst: UInt64 = 0

    static func directory(_ root: URL, _ id: [UInt8]) -> URL {
        root.appending(path: Hex.string(id), directoryHint: .isDirectory)
    }
    static func historyURL(_ directory: URL) -> URL { directory.appending(path: "history") }
    static func journalURL(_ directory: URL) -> URL { directory.appending(path: "journal") }

    /// The number of the next record.
    var end: UInt64 { journalFirst + UInt64(journalCount) }
    var count: Int { blocks.reduce(journalCount) { $0 + $1.frame.records } }
    var size: Int { historySize + journalSize }

    /// Takes over files that are there. The journal has to be written by `replaceJournal` before
    /// anything is appended to it.
    init(key: DataKey, directory: URL, dictionary: [UInt8], historySize: Int) throws {
        self.key = key
        self.directory = directory
        self.dictionary = dictionary
        self.historySize = historySize
        history = try File(Self.historyURL(directory))
        journal = try File(Self.journalURL(directory))
        journalSize = 0
    }

    /// New files without any record.
    static func create(_ root: URL, key: DataKey, dictionary: [UInt8]) throws -> Generation {
        let directory = directory(root, key.id)
        try Files.makeDirectory(directory)
        var bytes = Format.historyMagic + key.id
        bytes += try Frame.make(.dictionary, dictionary, first: 0, records: 0, key)
        try Files.replace(historyURL(directory), with: bytes)
        var generation = try Generation(key: key, directory: directory, dictionary: dictionary, historySize: bytes.count)
        try generation.replaceJournal([], first: 0)
        Files.syncDirectory(root)
        return generation
    }

    /// Takes over the journal as it is on disk.
    mutating func adopt(rows: [UInt8], count: Int, first: UInt64, size: Int) {
        journalRows = rows
        journalCount = count
        journalFirst = first
        journalSize = size
    }

    /// Puts a new journal with these rows in place of the old one.
    mutating func replaceJournal(_ rows: [UInt8], first: UInt64) throws {
        var bytes = Format.journalMagic + key.id
        bytes.appendU64(first)
        let (entries, count) = try seal(rows, from: first)
        bytes += entries
        journal = try Files.replace(Self.journalURL(directory), with: bytes)
        adopt(rows: rows, count: count, first: first, size: bytes.count)
    }

    /// One write for all the records, without waiting for the disk.
    mutating func append(_ rows: [UInt8]) throws {
        let (entries, count) = try seal(rows, from: end)
        do {
            try journal.write(entries)
        } catch {
            try? journal.truncate(to: journalSize)
            throw error
        }
        journalSize += entries.count
        journalRows += rows
        journalCount += count
    }

    func syncJournal() throws { try journal.sync() }

    private func seal(_ rows: [UInt8], from number: UInt64) throws -> (entries: [UInt8], count: Int) {
        var entries: [UInt8] = []
        entries.reserveCapacity(rows.count * 2)
        let records = Rows.records(rows)
        for (i, record) in records.enumerated() {
            let sealed = try Format.seal(
                Array(rows[record.range]), key, authenticating: Format.entryAAD(key, number + UInt64(i)))
            entries.appendU32(UInt32(sealed.count))
            entries += sealed
        }
        return (entries, records.count)
    }

    /// Adds a block to the history file. `syncHistory` makes it last.
    mutating func writeBlock(_ rows: [UInt8], first: UInt64) throws {
        let records = Rows.records(rows)
        let packed = try HistoryRows.pack(rows, dictionary: dictionary)
        let bytes = try Frame.make(.block, packed, first: first, records: records.count, key)
        do {
            try history.write(bytes)
        } catch {
            try? history.truncate(to: historySize)
            throw error
        }
        guard let frame = Frame(Data(bytes), at: 0) else { throw StoreError.failed }
        var placed = frame
        placed.offset = historySize
        blocks.append(Block(placed, records))
        historySize += bytes.count
    }

    func syncHistory() throws { try history.sync() }

    /// Cuts off a torn write at the end of the history file.
    mutating func truncateHistory(to length: Int) throws {
        try history.truncate(to: length)
        historySize = length
    }

    /// Moves the older rows of a full journal into blocks. The newest sentence stays, because it may go
    /// on, unless it is longer than any that is kept in one piece. A crash before the journal is
    /// replaced leaves rows in both files; loading takes them from the history.
    mutating func pack() throws {
        guard journalRows.count >= Self.blockSize else { return }
        let before = (size: historySize, blocks: blocks.count)
        var taken = 0
        var first = journalFirst
        do {
            while journalRows.count - taken >= Self.blockSize {
                let length = Rows.cut(journalRows, from: taken, target: Self.blockSize)
                if taken + length == journalRows.count { break }
                try writeBlock(Array(journalRows[taken..<taken + length]), first: first)
                first += UInt64(blocks[blocks.count - 1].frame.records)
                taken += length
            }
            guard taken > 0 else { return }
            try syncHistory()
        } catch {
            try? truncateHistory(to: before.size)
            blocks.removeSubrange(before.blocks...)
            throw error
        }
        let rest = Array(journalRows[taken...])
        let moved = Int(first - journalFirst)
        do {
            try replaceJournal(rest, first: first)
        } catch {
            // The old file stays in use. Its records keep their numbers, so appending goes on.
            adopt(rows: rest, count: journalCount - moved, first: first, size: journalSize)
            throw error
        }
    }
}
