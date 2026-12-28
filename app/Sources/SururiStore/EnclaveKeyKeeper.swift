import CryptoKit
import Foundation
import Security

/// Keeps data keys in the login keychain, each sealed to a key of its own that never leaves the
/// Secure Enclave of this Mac. There is no weaker way to fall back to.
public struct EnclaveKeyKeeper: KeyKeeper {
    public enum Failure: Error { case unavailable, keychain(OSStatus) }

    /// What a keychain item holds, as a property list.
    private struct Item: Codable {
        var version: Int
        var wrappingKey: Data
        var encapsulatedKey: Data
        var ciphertext: Data
    }

    private static let version = 1
    private static let suite = HPKE.Ciphersuite.P256_SHA256_AES_GCM_256
    private static let info = Data("sururi history key".utf8)
    private static let label = "Sururi 履歴の鍵"

    private let service: String

    public init(service: String) { self.service = service }

    public func create() throws -> DataKey {
        guard SecureEnclave.isAvailable else { throw Failure.unavailable }
        let wrapping = try SecureEnclave.P256.KeyAgreement.PrivateKey()
        var sender = try HPKE.Sender(recipientKey: wrapping.publicKey, ciphersuite: Self.suite, info: Self.info)
        let key = DataKey.random()
        let ciphertext = try key.key.withUnsafeBytes { try sender.seal(Data($0)) }
        let item = Item(
            version: Self.version, wrappingKey: wrapping.dataRepresentation,
            encapsulatedKey: sender.encapsulatedKey, ciphertext: ciphertext)
        var attributes = query(key.id)
        attributes[kSecAttrSynchronizable as String] = false
        attributes[kSecAttrLabel as String] = Self.label
        attributes[kSecValueData as String] = try PropertyListEncoder().encode(item)
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        return key
    }

    public func keys() throws -> [DataKey] {
        try ids().compactMap { id in
            guard let key = try? unwrap(id) else { return nil }
            return DataKey(id: id, key: key)
        }
    }

    public func ids() throws -> [[UInt8]] {
        // The file based keychain lists attributes of many items, but the data of one at a time.
        var all = query(nil)
        all[kSecMatchLimit as String] = kSecMatchLimitAll
        all[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(all as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let items = result as? [[String: Any]] else { throw Failure.keychain(status) }
        return items.compactMap { ($0[kSecAttrAccount as String] as? String).flatMap { Hex.id($0) } }
    }

    public func remove(_ id: [UInt8]) throws {
        let status = SecItemDelete(query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
    }

    private func unwrap(_ id: [UInt8]) throws -> SymmetricKey {
        var one = query(id)
        one[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(one as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { throw Failure.keychain(status) }
        let item = try PropertyListDecoder().decode(Item.self, from: data)
        guard item.version == Self.version else { throw Failure.unavailable }
        let wrapping = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: item.wrappingKey)
        var recipient = try HPKE.Recipient(
            privateKey: wrapping, ciphersuite: Self.suite, info: Self.info, encapsulatedKey: item.encapsulatedKey)
        let key = try recipient.open(item.ciphertext)
        guard key.count == 32 else { throw Failure.unavailable }
        return SymmetricKey(data: key)
    }

    private func query(_ id: [UInt8]?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        if let id { query[kSecAttrAccount as String] = Hex.string(id) }
        return query
    }
}
