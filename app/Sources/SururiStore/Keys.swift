import CryptoKit

/// The key that one generation of the history is encrypted with.
public struct DataKey: Sendable {
    public static let idLength = 16

    public let id: [UInt8]
    public let key: SymmetricKey

    public init(id: [UInt8], key: SymmetricKey) {
        self.id = id
        self.key = key
    }

    /// A new key from the system's random numbers.
    public static func random() -> DataKey {
        DataKey(id: (0..<idLength).map { _ in UInt8.random(in: .min ... .max) }, key: SymmetricKey(size: .bits256))
    }
}

/// Where data keys are kept.
public protocol KeyKeeper: Sendable {
    /// Every key that can be used now.
    func keys() throws -> [DataKey]
    /// The ids of all stored keys, also of those that cannot be read or unwrapped at the moment.
    /// Their files must not be taken for leftovers.
    func ids() throws -> [[UInt8]]
    /// Makes a new key and stores it.
    func create() throws -> DataKey
    func remove(_ id: [UInt8]) throws
}

/// Key ids as names of files and keychain accounts.
enum Hex {
    static func string(_ bytes: [UInt8]) -> String {
        let digits = [UInt8]("0123456789abcdef".utf8)
        return String(decoding: bytes.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] }, as: UTF8.self)
    }

    /// The id that a name stands for, or nil if it is not one.
    static func id(_ name: some StringProtocol) -> [UInt8]? {
        let text = Array(name.utf8)
        guard text.count == DataKey.idLength * 2 else { return nil }
        var out: [UInt8] = []
        for i in stride(from: 0, to: text.count, by: 2) {
            guard let byte = UInt8(String(decoding: text[i..<i + 2], as: UTF8.self), radix: 16) else { return nil }
            out.append(byte)
        }
        return string(out) == String(name) ? out : nil
    }
}
