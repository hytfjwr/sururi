import Foundation
import Testing
@testable import SururiStore

/// Writes to the login keychain, so only on request.
@Suite struct KeychainTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SURURI_KEYCHAIN_TEST"] != nil))
    func keysAreKeptAndRemoved() throws {
        let keeper = EnclaveKeyKeeper(service: "sururi.test.\(UUID().uuidString)")
        defer {
            for id in (try? keeper.ids()) ?? [] { try? keeper.remove(id) }
        }
        #expect(try keeper.keys().isEmpty)
        let made = [try keeper.create(), try keeper.create()]
        let read = try keeper.keys()
        #expect(read.count == 2)
        #expect(try keeper.ids().count == 2)
        // The same key: what one seals the other opens.
        for key in made {
            let other = try #require(read.first { $0.id == key.id })
            let sealed = try Format.seal([1, 2, 3], key, authenticating: [4])
            #expect(Format.open(Data(sealed), other, authenticating: [4]) == [1, 2, 3])
        }
        try keeper.remove(made[0].id)
        try keeper.remove(made[0].id)
        #expect(try keeper.ids() == [made[1].id])
    }
}
