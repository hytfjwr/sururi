import CryptoKit
import Foundation
import Synchronization

/// Seals bytes so that only this Mac can open them.
public protocol Sealer: Sendable {
    func seal(_ plain: Data) throws -> Data
    /// Throws if they were sealed on another Mac, or have changed.
    func open(_ sealed: Data) throws -> Data
}

/// Seals to a key that never leaves the Secure Enclave of this Mac. There is no weaker way to fall
/// back to. The key goes with what it has sealed, in a form that only this Mac can use, so nothing
/// is put in the keychain.
public final class EnclaveSealer: Sealer {
    public enum Failure: Error { case unavailable }

    /// The sealed form, as a property list.
    private struct Sealed: Codable {
        var version: Int
        var sealingKey: Data
        var encapsulatedKey: Data
        var ciphertext: Data
    }

    /// All that sealing needs of a key.
    private struct Key: Sendable {
        var representation: Data
        var publicKey: P256.KeyAgreement.PublicKey
    }

    private static let version = 1
    private static let suite = HPKE.Ciphersuite.P256_SHA256_AES_GCM_256
    private static let info = Data("sururi user dictionary".utf8)

    /// The key opened or made last, so that there is one key for a file and not one for each time
    /// that it is saved.
    private let kept = Mutex<Key?>(nil)

    public init() {}

    public func seal(_ plain: Data) throws -> Data {
        let key = try kept.withLock { kept in
            if let kept { return kept }
            guard SecureEnclave.isAvailable else { throw Failure.unavailable }
            let made = try SecureEnclave.P256.KeyAgreement.PrivateKey()
            let key = Key(representation: made.dataRepresentation, publicKey: made.publicKey)
            kept = key
            return key
        }
        var sender = try HPKE.Sender(recipientKey: key.publicKey, ciphersuite: Self.suite, info: Self.info)
        let ciphertext = try sender.seal(plain)
        return try PropertyListEncoder().encode(Sealed(
            version: Self.version, sealingKey: key.representation,
            encapsulatedKey: sender.encapsulatedKey, ciphertext: ciphertext))
    }

    public func open(_ sealed: Data) throws -> Data {
        guard SecureEnclave.isAvailable else { throw Failure.unavailable }
        let item = try PropertyListDecoder().decode(Sealed.self, from: sealed)
        guard item.version == Self.version else { throw Failure.unavailable }
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: item.sealingKey)
        var recipient = try HPKE.Recipient(
            privateKey: key, ciphersuite: Self.suite, info: Self.info, encapsulatedKey: item.encapsulatedKey)
        let plain = try recipient.open(item.ciphertext)
        kept.withLock { $0 = Key(representation: item.sealingKey, publicKey: key.publicKey) }
        return plain
    }
}
