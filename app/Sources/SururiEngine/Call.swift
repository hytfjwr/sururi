import CSururi

/// Why a call into the engine gave no result.
public enum EngineError: Error, Equatable {
    /// The engine refused the input.
    case malformed
    /// The engine stopped at an error of its own. The number is Blood's trap code.
    case trapped(Int32)
    case noMemory
}

/// Runs an engine function that writes at most `capacity` bytes and returns how many there are.
/// When that is more, it runs once more with a buffer of the right size.
func fill(_ capacity: Int, _ call: (UnsafeMutablePointer<UInt8>, Int) -> Int64) throws(EngineError) -> [UInt8] {
    var size = capacity
    while true {
        var needed: Int64 = 0
        let bytes = [UInt8](unsafeUninitializedCapacity: size) { buffer, count in
            needed = call(buffer.baseAddress!, size)
            count = needed > 0 && needed <= Int64(size) ? Int(needed) : 0
        }
        try check(needed)
        if needed <= Int64(size) { return bytes }
        size = Int(needed)
    }
}

/// Tells an error from a result. A trap makes a function return 0, which some also return when
/// there is nothing to say.
func check(_ result: Int64) throws(EngineError) {
    if result < 0 { throw .malformed }
    if result == 0 {
        let code = sururi_last_trap_code()
        if code != 0 { throw .trapped(code) }
    }
}

extension Array where Element == UInt8 {
    /// The address and length of the bytes, as the engine takes them.
    @inline(__always)
    func pass<R>(_ body: (UnsafePointer<UInt8>?, Int) -> R) -> R {
        withUnsafeBufferPointer { body($0.baseAddress, $0.count) }
    }

    public func u16(_ at: Int) -> Int { Int(self[at]) | Int(self[at + 1]) << 8 }

    public func u32(_ at: Int) -> UInt32 {
        UInt32(self[at]) | UInt32(self[at + 1]) << 8 | UInt32(self[at + 2]) << 16 | UInt32(self[at + 3]) << 24
    }

    public mutating func appendU16(_ v: Int) {
        append(UInt8(truncatingIfNeeded: v))
        append(UInt8(truncatingIfNeeded: v >> 8))
    }

    public mutating func appendU32(_ v: UInt32) {
        for shift in stride(from: UInt32(0), to: 32, by: 8) { append(UInt8(truncatingIfNeeded: v >> shift)) }
    }

    public mutating func appendU64(_ v: UInt64) {
        for shift in stride(from: UInt64(0), to: 64, by: 8) { append(UInt8(truncatingIfNeeded: v >> shift)) }
    }

    public mutating func putU32(_ at: Int, _ v: UInt32) {
        for i in 0..<4 { self[at + i] = UInt8(truncatingIfNeeded: v >> UInt32(i * 8)) }
    }
}
