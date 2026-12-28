import SururiEngine

/// Walking rows, the engine's form of records (see `hist.record` in the engine). Meant for rows
/// that the engine has checked.
enum Rows {
    static let continues: UInt8 = 1
    static let flagsAt = 2
    private static let header = 8

    struct Record {
        var range: Range<Int>
        var continues: Bool
        var time: UInt32
    }

    static func records(_ rows: [UInt8]) -> [Record] {
        var out: [Record] = []
        var at = 0
        while at + header <= rows.count {
            let length = rows.u16(at)
            guard length >= header, at + length <= rows.count else { break }
            out.append(Record(
                range: at..<at + length, continues: rows[at + flagsAt] & continues != 0, time: rows.u32(at + 4)))
            at += length
        }
        return out
    }

    /// The length of the first block to take from the rows behind `from`: up to the last sentence
    /// start within `target` bytes, or else up to the next one, or else everything. A sentence of
    /// several blocks' length is cut anywhere between two records.
    static func cut(_ rows: [UInt8], from: Int, target: Int) -> Int {
        var last: Int?
        var at = from
        while at + header <= rows.count {
            let offset = at - from
            if offset > 0, rows[at + flagsAt] & continues == 0 {
                if offset <= target {
                    last = offset
                } else {
                    return last ?? offset
                }
            }
            if last == nil, offset >= target * 4 { return offset }
            let length = rows.u16(at)
            guard length >= header else { break }
            at += length
        }
        return last ?? rows.count - from
    }

    /// Where the newest sentence starts.
    static func lastSentenceStart(_ rows: [UInt8]) -> Int {
        records(rows).last { !$0.continues }?.range.lowerBound ?? 0
    }
}
