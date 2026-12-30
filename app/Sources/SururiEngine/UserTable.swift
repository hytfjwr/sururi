import CSururi
import Foundation

/// Something that the person has registered.
public struct UserWord: Equatable, Hashable, Sendable {
    public enum Kind: Sendable {
        /// It finds its place in sentences, like the words of the dictionary.
        case word
        /// It stands alone, such as an address, and is offered only for all of an input.
        case text
    }

    /// As `normalized` gives it.
    public var reading: String
    public var text: String
    public var kind: Kind
    /// When it was registered, in seconds since 1970.
    public var time: UInt32

    public init(reading: String, text: String, kind: Kind, time: UInt32) {
        self.reading = reading
        self.text = text
        self.kind = kind
        self.time = time
    }

    /// In codes.
    public static let maxReading = 60
    /// In bytes.
    private static let maxWord = 255
    public static let maxText = 4000

    /// A reading as it is looked up: in hiragana, or in small letters of half width. Nil if there is
    /// nothing, or something that cannot be typed, such as kanji.
    public static func normalized(_ reading: String) -> String? { normal(reading)?.text }

    private static func normal(_ reading: String) -> (text: String, codes: [UInt8])? {
        var out = String.UnicodeScalarView()
        for c in reading.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars
        where !c.properties.isWhitespace {
            let isKatakana = (0x30A1...0x30F6).contains(c.value)
            out.append(isKatakana ? Unicode.Scalar(c.value - 0x60)! : c)
        }
        let text = String(out)
        guard let codes = Kana.encode(text), (1...maxReading).contains(codes.count) else { return nil }
        return (text, codes)
    }

    /// A text without what nobody can see in it: control characters, and marks that turn round the direction of a
    /// line or take no room. With those one text could look like another. Each line ends in the same way.
    public static func cleaned(_ text: String) -> String {
        if !text.unicodeScalars.contains(where: isHidden) { return text }
        var out = String.UnicodeScalarView()
        for c in text { out.append(contentsOf: c.isNewline ? "\n".unicodeScalars : c.unicodeScalars.filter { !isHidden($0) }) }
        return String(out)
    }

    private static func isHidden(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x09, 0x0A: false
        case 0...0x1F, 0x7F...0x9F, 0x200B, 0x2028, 0x2029, 0x202A...0x202E, 0x2060, 0x2066...0x2069, 0xFEFF: true
        default: false
        }
    }

    /// The codes of the reading, or nil if this cannot be registered.
    fileprivate var codes: [UInt8]? {
        guard let normal = Self.normal(reading), normal.text.utf8.elementsEqual(reading.utf8),
              (1...(kind == .word ? Self.maxWord : Self.maxText)).contains(text.utf8.count),
              kind == .text || !text.contains(where: \.isNewline), !text.unicodeScalars.contains(where: Self.isHidden)
        else { return nil }
        return normal.codes
    }

    public var isValid: Bool { codes != nil }
}

/// The user dictionary as the engine reads it. It does not change, so any thread may read it.
public final class UserTable: Sendable {
    public static let empty = UserTable(bytes: [])

    /// See `conv.user` in the engine.
    private let bytes: [UInt8]
    private static let head = 4
    private static let row = 12

    private init(bytes: [UInt8]) { self.bytes = bytes }

    /// Leaves out what is not valid. Of those with the same reading the newest comes first.
    public init(_ words: [UserWord]) throws(EngineError) {
        let rows = words.compactMap { word in word.codes.map { (codes: $0, word: word) } }
            .enumerated()
            .sorted { a, b in
                if a.element.codes != b.element.codes { return a.element.codes.lexicographicallyPrecedes(b.element.codes) }
                let (new, old) = (a.element.word.time, b.element.word.time)
                return new == old ? a.offset > b.offset : new > old
            }
            .map(\.element)
        var bytes: [UInt8] = []
        if !rows.isEmpty {
            bytes.appendU32(UInt32(rows.count))
            var at = Self.head + rows.count * Self.row
            for (codes, word) in rows {
                bytes.appendU32(UInt32(at))
                bytes.appendU32(word.time)
                bytes.append(UInt8(codes.count))
                bytes.append(word.kind == .text ? 1 : 0)
                bytes.appendU16(word.text.utf8.count)
                at += codes.count + word.text.utf8.count
            }
            for (codes, word) in rows {
                bytes += codes
                bytes += word.text.utf8
            }
            guard bytes.pass(sururi_user_check) == 1 else { throw .malformed }
        }
        self.bytes = bytes
    }

    /// The address and length of the bytes, as the engine takes them.
    @inline(__always)
    func pass<R>(_ body: (UnsafePointer<UInt8>?, Int) -> R) -> R { bytes.pass(body) }

    public var isEmpty: Bool { bytes.isEmpty }
    private var count: Int { bytes.isEmpty ? 0 : Int(bytes.u32(0)) }

    /// The reading of an entry, and where its text begins and ends.
    private func entry(_ i: Int) -> (reading: ArraySlice<UInt8>, text: Range<Int>, kind: UserWord.Kind) {
        let row = Self.head + i * Self.row
        let start = Int(bytes.u32(row))
        let text = start + Int(bytes[row + 8])
        return (bytes[start..<text], text..<text + bytes.u16(row + 10), bytes[row + 9] == 0 ? .word : .text)
    }

    /// What is registered for a reading. Capitals count as small letters.
    public func find(_ reading: [UInt8]) -> [(text: [UInt8], kind: UserWord.Kind)] {
        let key = reading.map { (0x41...0x5A).contains($0) ? $0 + 0x20 : $0 }
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if entry(middle).reading.lexicographicallyPrecedes(key) { low = middle + 1 } else { high = middle }
        }
        var found: [(text: [UInt8], kind: UserWord.Kind)] = []
        while low < count, case let entry = entry(low), entry.reading.elementsEqual(key) {
            found.append((Array(bytes[entry.text]), entry.kind))
            low += 1
        }
        return found
    }
}
