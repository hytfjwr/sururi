import CSururi
import Darwin

/// An index of the history in memory. It does not change, so any thread may read it.
///
/// It has pages of its own, which go back to the system as soon as it is let go. An index can take
/// tens of megabytes and is replaced again and again, and the allocator would hold on to the memory
/// of the old ones.
public final class HistoryIndex: @unchecked Sendable {
    public static let empty = HistoryIndex(nil, 0)

    private let start: UnsafeMutablePointer<UInt8>?
    /// In bytes.
    public let size: Int

    private init(_ start: UnsafeMutablePointer<UInt8>?, _ size: Int) {
        self.start = start
        self.size = size
    }

    deinit {
        if let start { munmap(start, size) }
    }

    /// An index in new pages with room for `room` bytes. `write` returns how many it has written, or
    /// a number over `room` if they do not fit, and then the result is nil.
    private static func make(
        _ room: Int, _ write: (UnsafeMutablePointer<UInt8>) throws(EngineError) -> Int
    ) throws(EngineError) -> HistoryIndex? {
        guard let pages = mmap(nil, room, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0), pages != MAP_FAILED
        else { throw .noMemory }
        let start = pages.assumingMemoryBound(to: UInt8.self)
        var used = 0
        // What is not used goes back at once, or everything if there is no index.
        defer { if used < room { munmap(pages + used, room - used) } }
        let written = try write(start)
        guard written > 0, written <= room else { return nil }
        let page = Int(getpagesize())
        used = (written + page - 1) / page * page
        return HistoryIndex(start, written)
    }

    /// For tests: any bytes, which may not be an index at all.
    static func copying(_ bytes: [UInt8]) throws(EngineError) -> HistoryIndex {
        let index = try make(bytes.count + 1) { out in
            for (i, byte) in bytes.enumerated() { out[i] = byte }
            return bytes.count
        }
        return index ?? .empty
    }

    public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
        try body(UnsafeRawBufferPointer(start: start, count: size))
    }

    /// The address and length of the bytes, as the engine takes them.
    @inline(__always)
    func pass<R>(_ body: (UnsafePointer<UInt8>?, Int) -> R) -> R { body(start, size) }

    /// A new index of everything in this one and of more rows.
    public func adding(_ rows: [UInt8]) throws(EngineError) -> HistoryIndex {
        // An index takes about 50 to 70 bytes per record, and rows about as much. Pages that stay
        // untouched cost nothing, so the room may be ample.
        var room = size + rows.count * 2 + 4096
        while true {
            var needed = 0
            let index = try Self.make(room) { out throws(EngineError) in
                let n = pass { old, count in rows.pass { sururi_index_build(old, count, $0, $1, out, room) } }
                try check(n)
                needed = Int(n)
                return needed
            }
            if let index { return index }
            room = needed
        }
    }
}
