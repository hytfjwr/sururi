import CSururi

/// The engine's functions for records of the history. "Rows" are records back to back, in the
/// form that `hist.record` in the engine describes. An empty dictionary means none.
public enum HistoryRows {
    /// The number of records, if all of them are well formed.
    public static func count(_ rows: [UInt8]) throws(EngineError) -> Int {
        let n = rows.pass { sururi_rows_check($0, $1) }
        try check(n)
        return Int(n)
    }

    /// Compresses rows into a block.
    public static func pack(_ rows: [UInt8], dictionary: [UInt8]) throws(EngineError) -> [UInt8] {
        try fill(rows.count + 1024) { out, size in
            rows.pass { r, n in dictionary.pass { sururi_block_pack(r, n, $0, $1, out, size) } }
        }
    }

    /// The rows of a block.
    public static func unpack(_ block: [UInt8], dictionary: [UInt8]) throws(EngineError) -> [UInt8] {
        try fill(1 << 17) { out, size in
            block.pass { b, n in dictionary.pass { sururi_block_unpack(b, n, $0, $1, out, size) } }
        }
    }

    /// Searches a block. The query and the result are described at `hist.find` in the engine.
    public static func find(
        _ query: [UInt8], block: [UInt8], dictionary: [UInt8], limit: Int
    ) throws(EngineError) -> [UInt8] {
        try fill(1 << 14) { out, size in
            block.pass { b, n in
                dictionary.pass { d, m in
                    query.pass { sururi_block_find(b, n, d, m, $0, $1, UInt32(clamping: limit), out, size) }
                }
            }
        }
    }

    /// Searches rows that are not packed.
    public static func find(_ query: [UInt8], rows: [UInt8], limit: Int) throws(EngineError) -> [UInt8] {
        try fill(1 << 14) { out, size in
            rows.pass { r, n in query.pass { sururi_rows_find(r, n, $0, $1, UInt32(clamping: limit), out, size) } }
        }
    }

    /// A compression dictionary of at most `limit` bytes that suits these rows.
    public static func chooseDictionary(_ rows: [UInt8], limit: Int) throws(EngineError) -> [UInt8] {
        try fill(limit) { out, size in rows.pass { sururi_dict_choose($0, $1, UInt32(clamping: limit), out, size) } }
    }
}

extension HistoryIndex {
    /// A new index of everything in this one and of more rows.
    public func adding(_ rows: [UInt8]) throws(EngineError) -> HistoryIndex {
        // An index takes about 50 to 70 bytes per record, and rows about as much.
        HistoryIndex(try fill(bytes.count + rows.count * 2 + 4096) { out, size in
            bytes.pass { b, n in rows.pass { sururi_index_build(b, n, $0, $1, out, size) } }
        })
    }
}
