import CryptoKit
import Foundation
import SururiEngine

/// The bytes of the two files, and the sealing of what is in them. Numbers are little-endian.
///
/// - `history`: magic, key id, then frames. A frame is `u8` kind, 3 zeros, `u32` length of the
///   sealed bytes, `u64` number of the first record, `u32` number of records, `u32` zero, then the
///   sealed bytes. The first frame is the compression dictionary, the others are blocks.
/// - `journal`: magic, key id, `u64` number of the first record, then entries of `u32` length and
///   the sealed bytes of one record.
enum Format {
    static let historyMagic = [UInt8]("SRRHIST1".utf8)
    static let journalMagic = [UInt8]("SRRJRNL1".utf8)
    static let historyHeader = 8 + DataKey.idLength
    static let journalHeader = historyHeader + 8
    static let frameHeader = 24
    /// Nonce and tag.
    static let sealOverhead = 28
    static let maxEntry = 0xFFFF + sealOverhead
    /// Record numbers read from a file stay below this, so that sums of them cannot overflow.
    static let maxNumber: UInt64 = 1 << 48

    static func seal(_ plain: [UInt8], _ key: DataKey, authenticating aad: [UInt8]) throws -> [UInt8] {
        guard let sealed = try AES.GCM.seal(plain, using: key.key, authenticating: aad).combined else {
            throw StoreError.failed
        }
        return [UInt8](sealed)
    }

    /// The plain bytes, or nil if they are not what was sealed with this key and `aad`.
    static func open(_ sealed: Data, _ key: DataKey, authenticating aad: [UInt8]) -> [UInt8]? {
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key.key, authenticating: aad)
        else { return nil }
        return [UInt8](plain)
    }

    static func entryAAD(_ key: DataKey, _ number: UInt64) -> [UInt8] {
        var aad = journalMagic + key.id
        aad.appendU64(number)
        return aad
    }

    static func u32(_ data: Data, _ at: Int) -> UInt32 {
        var value: UInt32 = 0
        for i in 0..<4 { value |= UInt32(data[data.startIndex + at + i]) << (8 * UInt32(i)) }
        return value
    }

    static func u64(_ data: Data, _ at: Int) -> UInt64 {
        UInt64(u32(data, at)) | UInt64(u32(data, at + 4)) << 32
    }
}

/// One entry of a journal.
struct JournalEntry {
    /// The least that an entry takes: its length, nonce and tag, and a record of one letter.
    private static let shortest = 4 + Format.sealOverhead + 16

    let number: UInt64
    let row: [UInt8]
    let start: Int
    /// Where the next one starts.
    let end: Int

    /// The entry at `offset`, if the one with this number is there.
    private init?(_ data: Data, at offset: Int, _ key: DataKey, number: UInt64) {
        guard let end = Self.end(data, at: offset) else { return nil }
        let base = data.startIndex
        guard let row = Format.open(
            data[base + offset + 4..<base + end], key, authenticating: Format.entryAAD(key, number)) else { return nil }
        self.number = number
        self.row = row
        self.start = offset
        self.end = end
    }

    /// Where the entry at `offset` ends by its length, or nil if that makes no sense.
    static func end(_ data: Data, at offset: Int) -> Int? {
        guard offset + 4 <= data.count else { return nil }
        let length = Int(Format.u32(data, offset))
        guard length >= Format.sealOverhead, length <= Format.maxEntry, length <= data.count - offset - 4 else { return nil }
        return offset + 4 + length
    }

    /// Whether the length at `offset` is one that is never written. A torn write has none, zeros, or one
    /// that goes past the end.
    static func isDamaged(_ data: Data, at offset: Int) -> Bool {
        guard offset + 4 <= data.count else { return false }
        let length = Int(Format.u32(data, offset))
        return length > 0 && length < Format.sealOverhead || length > Format.maxEntry
    }

    /// The first entry of a journal that can be read, and the number that the journal starts with: the one
    /// that it says itself, or `end`, the one behind the last block.
    static func first(_ data: Data, _ key: DataKey, behind end: UInt64) -> (entry: JournalEntry, number: UInt64)? {
        guard data.count >= Format.journalHeader else { return nil }
        let stated = Format.u64(data, Format.historyHeader)
        return (stated == end ? [end] : [stated, end]).filter { $0 < Format.maxNumber }.compactMap { number in
            next(data, from: Format.journalHeader, key, number: number).map { (entry: $0, number: number) }
        }.min { $0.entry.start < $1.entry.start }
    }

    /// The first entry from `offset` on that can be read, where the one at `offset` has this number.
    /// The length of a damaged one may be wrong, so the next can be anywhere behind it. It has the
    /// same number if the first is a torn write that was tried again.
    static func next(_ data: Data, from offset: Int, _ key: DataKey, number: UInt64) -> JournalEntry? {
        if let entry = JournalEntry(data, at: offset, key, number: number) { return entry }
        // Few places look like the start of an entry. There are many only if all are damaged.
        var tries = 20_000
        var at = offset + 1
        while at < data.count {
            if end(data, at: at) != nil {
                for skipped in 0...UInt64((at - offset) / shortest) {
                    if let entry = JournalEntry(data, at: at, key, number: number + skipped) { return entry }
                    tries -= 1
                    if tries == 0 { return nil }
                }
            }
            at += 1
        }
        return nil
    }
}

/// One frame of a history file.
struct Frame: Sendable {
    enum Kind: UInt8, Sendable { case dictionary = 1, block = 2 }

    var kind: Kind
    var offset: Int
    var sealedLength: Int
    var first: UInt64
    var records: Int

    var end: Int { offset + Format.frameHeader + sealedLength }

    /// The frame at `offset`, if a whole one that makes sense is there.
    init?(_ data: Data, at offset: Int) {
        guard offset + Format.frameHeader <= data.count else { return nil }
        let base = data.startIndex + offset
        guard let kind = Kind(rawValue: data[base]), data[base + 1] == 0, data[base + 2] == 0, data[base + 3] == 0,
              Format.u32(data, offset + 20) == 0
        else { return nil }
        let length = Int(Format.u32(data, offset + 4))
        let first = Format.u64(data, offset + 8)
        guard length >= Format.sealOverhead, length <= data.count - offset - Format.frameHeader,
              first < Format.maxNumber
        else { return nil }
        self.kind = kind
        self.offset = offset
        sealedLength = length
        self.first = first
        records = Int(Format.u32(data, offset + 16))
    }

    private static func aad(_ key: DataKey, _ header: [UInt8]) -> [UInt8] {
        Format.historyMagic + key.id + header
    }

    /// The bytes of a new frame.
    static func make(_ kind: Kind, _ plain: [UInt8], first: UInt64, records: Int, _ key: DataKey) throws -> [UInt8] {
        var header: [UInt8] = [kind.rawValue, 0, 0, 0]
        header.appendU32(UInt32(plain.count + Format.sealOverhead))
        header.appendU64(first)
        header.appendU32(UInt32(records))
        header.appendU32(0)
        return header + (try Format.seal(plain, key, authenticating: aad(key, header)))
    }

    /// What the frame holds, or nil if it has been changed or cut off.
    func open(_ data: Data, _ key: DataKey) -> [UInt8]? {
        guard end <= data.count else { return nil }
        let base = data.startIndex + offset
        let header = [UInt8](data[base..<base + Format.frameHeader])
        return Format.open(
            data[base + Format.frameHeader..<base + Format.frameHeader + sealedLength], key,
            authenticating: Self.aad(key, header))
    }

    /// The frames of a history file in the order they are in. Where no frame can be told from the
    /// bytes, the next authentic one is looked for, so that one damaged length does not lose what
    /// follows. `end` is behind the last frame: what comes after it is a torn write.
    static func scan(_ data: Data, _ key: DataKey) -> (frames: [Frame], end: Int, skipped: Int) {
        var frames: [Frame] = []
        var skipped = 0
        var end = Format.historyHeader
        var at = end
        while at < data.count {
            if let frame = Frame(data, at: at) {
                frames.append(frame)
                at = frame.end
                end = at
                if at < data.count { continue }
            }
            // A damaged length may have led here, from past the start of the next frame.
            let misled = frames.last.flatMap { $0.open(data, key) == nil ? $0.offset : nil }
            if misled == nil && at == data.count { break }
            var next = (misled ?? at) + 1
            while next < data.count, Frame(data, at: next)?.open(data, key) == nil { next += 1 }
            if next >= data.count { break }
            // The damaged frame stays in the list and is counted when it is read.
            if misled == nil { skipped += 1 }
            at = next
        }
        return (frames, end, skipped)
    }
}
