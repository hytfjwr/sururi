import CSururi
import Foundation

/// The dictionary, mapped into memory and never copied.
public final class DictionaryFile: Sendable {
    public enum Failure: Error { case unreadable, damaged }

    // Read-only memory that stays until `deinit`.
    nonisolated(unsafe) let start: UnsafePointer<UInt8>
    let count: Int

    public init(_ url: URL) throws(Failure) {
        let file = open(url.path, O_RDONLY)
        guard file >= 0 else { throw .unreadable }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_size > 0,
              let map = mmap(nil, Int(info.st_size), PROT_READ, MAP_PRIVATE, file, 0), map != MAP_FAILED
        else { throw .unreadable }
        start = UnsafePointer(map.assumingMemoryBound(to: UInt8.self))
        count = Int(info.st_size)
        if sururi_dic_check(start, count) != 1 { throw .damaged }
    }

    // It also runs when the initializer has refused the file.
    deinit { munmap(UnsafeMutableRawPointer(mutating: start), count) }
}

/// The romaji table of the dictionary.
extension DictionaryFile {
    /// What a key does in a state.
    public struct Step: Equatable, Sendable {
        /// The state afterwards. 0 means that no key is waiting to become kana.
        public var state: UInt8
        /// The codes that came out.
        public var codes: [UInt8]
    }

    /// `key` must be printable ASCII, and `state` one that `step` has given, or 0.
    public func step(_ state: UInt8, _ key: UInt8) -> Step {
        let bits = sururi_romaji_step(start, count, UInt32(state), UInt32(key))
        // Not in the table: the key stands for itself.
        if bits == .max { return Step(state: 0, codes: [key]) }
        return Step(state: UInt8(truncatingIfNeeded: bits), codes: codes(bits >> 8))
    }

    /// What the waiting keys of a state become when no key follows.
    public func flush(_ state: UInt8) -> [UInt8] { codes(sururi_romaji_flush(start, count, UInt32(state))) }

    /// The waiting keys of a state.
    public func pending(_ state: UInt8) -> [UInt8] { codes(sururi_romaji_pending(start, count, UInt32(state))) }

    /// The usual keys for a code. Codes below 0x80 are ASCII and stand for themselves.
    public func spelling(_ code: UInt8) -> [UInt8] {
        code < 0x80 ? [code] : codes(sururi_romaji_spelling(start, count, UInt32(code)))
    }

    /// A number of bytes in the lowest byte, and the bytes above it.
    private func codes(_ bits: UInt64) -> [UInt8] {
        if bits == .max { return [] }
        return (0..<(bits & 0xFF)).map { UInt8(truncatingIfNeeded: bits >> (8 * ($0 + 1))) }
    }
}
