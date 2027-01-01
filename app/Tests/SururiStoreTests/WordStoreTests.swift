import CryptoKit
import Foundation
import SururiEngine
import Synchronization
import Testing
@testable import SururiStore

/// Stands for one Mac: what it seals, only it can open. With switches for what can go wrong.
private final class MemorySealer: Sealer {
    struct State {
        var failsSeal = false
        var failsOpen = false
        var opened = 0
    }
    struct Failure: Error {}

    let state = Mutex(State())
    private let key = SymmetricKey(size: .bits256)

    func seal(_ plain: Data) throws -> Data {
        if state.withLock({ $0.failsSeal }) { throw Failure() }
        return try #require(try AES.GCM.seal(plain, using: key).combined)
    }

    func open(_ sealed: Data) throws -> Data {
        state.withLock { $0.opened += 1 }
        if state.withLock({ $0.failsOpen }) { throw Failure() }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key)
    }
}

/// A directory that is not there yet, with the file in it.
private struct Folder {
    let directory = temporary.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    var file: URL { directory.appending(path: "words") }

    func write(_ data: Data) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: file)
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

private func word(
    _ reading: String, _ text: String, _ kind: UserWord.Kind = .word, time: UInt32 = baseTime
) -> UserWord {
    UserWord(reading: reading, text: text, kind: kind, time: time)
}

private func found(_ table: UserTable, _ reading: String) -> [String] {
    table.find(Kana.encode(reading) ?? []).map { String(decoding: $0.text, as: UTF8.self) }
}

/// A store that has loaded. `close` returns after all that the queue was asked to do before.
@MainActor private func open(_ file: URL, _ sealer: any Sealer, patience: Double = 2) async -> WordStore {
    let store = WordStore(file: file, sealer: sealer, patience: patience)
    store.start()
    await store.close()
    return store
}

/// Like `wait(until:)`, for what only the main actor may read.
@MainActor private func wait(for store: WordStore, to become: WordStore.State) async throws {
    for _ in 0..<3000 where store.state != become { try await Task.sleep(for: .milliseconds(10)) }
}

/// A property list as a later or another version could have written it.
private func contents(version: Int, _ words: [[String: Any]]) throws -> Data {
    let list: [String: Any] = ["version": version, "words": words]
    return try PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)
}

@Suite @MainActor struct WordStoreTests {
    @Test func whatIsRegisteredStays() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let entries = [
            word("へるみお", "Hermio", time: baseTime + 2), word("じゅうしょ", "東京都\n千代田区\n\n1-1", .text, time: baseTime),
            word("rust", "Rust言語", time: .max), word("はし", "橋", time: 0),
        ]
        let store = await open(folder.file, sealer)
        for entry in entries { #expect(store.put(entry)) }
        #expect(store.words == entries && found(store.table, "rust") == ["Rust言語"])
        await store.close()
        #expect(store.state == .ready)

        let again = await open(folder.file, sealer)
        #expect(again.state == .ready && again.words == entries)
        #expect(found(again.table, "じゅうしょ") == ["東京都\n千代田区\n\n1-1"] && found(again.table, "へるみお") == ["Hermio"])
    }

    @Test func nothingIsThereAtFirst() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let store = WordStore(file: folder.file, sealer: MemorySealer())
        #expect(store.state == .loading && store.words.isEmpty && store.table.isEmpty)
        store.start()
        await store.close()
        #expect(store.state == .ready && store.words.isEmpty && store.table.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.directory.path))
    }

    /// Tables are compared by identity, so there is only one empty one.
    @Test func anEmptyDictionaryHasTheEmptyTable() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let store = WordStore(file: folder.file, sealer: sealer)
        #expect(!store.isLoaded && store.table === UserTable.empty)
        store.start()
        await store.close()
        #expect(store.isLoaded && store.table === UserTable.empty)

        store.put(word("はし", "橋"))
        #expect(store.table !== UserTable.empty)
        store.remove([word("はし", "橋")])
        #expect(store.words.isEmpty && store.table === UserTable.empty)
        await store.close()
        #expect(FileManager.default.fileExists(atPath: folder.file.path))

        let again = await open(folder.file, sealer)
        #expect(again.state == .ready && again.words.isEmpty && again.table === UserTable.empty)
    }

    @Test func theFileShowsNothingAndIsForItsOwnerAlone() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let store = await open(folder.file, MemorySealer())
        store.put(word("meado", "hanako@example.com", .text))
        store.put(word("かいぎ", "会議室"))
        await store.close()

        let data = try Data(contentsOf: folder.file)
        for plain in ["meado", "hanako@example.com", "かいぎ", "会議室"] {
            for encoding in [String.Encoding.utf8, .utf16BigEndian, .utf16LittleEndian] {
                #expect(data.range(of: try #require(plain.data(using: encoding))) == nil)
            }
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.file.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.directory.path) == ["words"])
    }

    enum Damage: CaseIterable { case otherMac, flippedByte, newerVersion, notAList, unknownKind }

    @Test(arguments: Damage.allCases)
    func whatCannotBeOpenedStaysUntilItIsGivenUp(damage: Damage) async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let first = await open(folder.file, sealer)
        first.put(word("はし", "橋"))
        await first.close()
        let row: [String: Any] = ["reading": "はし", "text": "橋", "kind": 2, "time": 1]
        switch damage {
        case .otherMac: try folder.write(MemorySealer().seal(contents(version: 1, [])))
        case .flippedByte: try flip(folder.file, at: 20)
        case .newerVersion: try folder.write(sealer.seal(contents(version: 2, [])))
        case .notAList: try folder.write(sealer.seal(Data("はし".utf8)))
        case .unknownKind: try folder.write(sealer.seal(contents(version: 1, [row])))
        }
        let bytes = try Data(contentsOf: folder.file)

        let store = await open(folder.file, sealer)
        var changes = 0
        store.onChange = { changes += 1 }
        #expect(store.state == .unreadable && store.words.isEmpty && store.table.isEmpty)
        #expect(!store.put(word("かわ", "川")))
        #expect(store.add([word("かわ", "川")]) == 0)
        store.remove([word("はし", "橋")])
        await store.close()
        #expect(changes == 0 && store.state == .unreadable)
        #expect(try Data(contentsOf: folder.file) == bytes)

        store.startAnew()
        #expect(changes == 1 && store.state == .ready && store.words.isEmpty)
        await store.close()
        #expect(!FileManager.default.fileExists(atPath: folder.file.path))
        #expect(store.put(word("かわ", "川")))
        await store.close()
        #expect(await open(folder.file, sealer).words == [word("かわ", "川")])
    }

    @Test func anotherTryLoadsWhatIsThere() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let first = await open(folder.file, sealer)
        first.put(word("はし", "橋"))
        await first.close()

        sealer.state.withLock { $0.failsOpen = true }
        let store = await open(folder.file, sealer)
        #expect(store.state == .unreadable)
        sealer.state.withLock { $0.failsOpen = false }
        var states: [WordStore.State] = []
        store.onChange = { states.append(store.state) }
        store.start()
        store.start()
        #expect(store.state == .loading)
        store.startAnew()
        #expect(!store.put(word("かわ", "川")))
        await store.close()
        #expect(states == [.loading, .ready] && store.words == [word("はし", "橋")] && found(store.table, "はし") == ["橋"])
    }

    @Test func nothingIsTakenBeforeLoadingHasFinished() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let first = await open(folder.file, sealer)
        first.put(word("はし", "橋"))
        await first.close()

        let store = WordStore(file: folder.file, sealer: sealer)
        #expect(!store.put(word("かわ", "川")))
        store.start()
        #expect(!store.put(word("かわ", "川")))
        #expect(store.add([word("かわ", "川")]) == 0)
        store.remove([word("はし", "橋")])
        await store.close()
        #expect(store.words == [word("はし", "橋")])
        #expect(await open(folder.file, sealer).words == [word("はし", "橋")])
    }

    @Test func theSameWordIsThereOnce() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let store = await open(folder.file, MemorySealer())
        store.put(word("はし", "橋"))
        store.put(word("かわ", "川"))
        #expect(store.put(word("はし", "橋", time: baseTime + 1)))
        #expect(store.words == [word("はし", "橋", time: baseTime + 1), word("かわ", "川")])
        #expect(store.put(word("はし", "橋", .text)))
        #expect(store.words.count == 3 && found(store.table, "はし") == ["橋", "橋"])
    }

    @Test func replacingKeepsThePlace() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let store = await open(folder.file, MemorySealer())
        let (bridge, river, sea) = (word("はし", "橋"), word("かわ", "川"), word("うみ", "海"))
        store.add([bridge, river, sea])

        let edge = word("はし", "端", time: baseTime + 1)
        #expect(store.put(edge, replacing: river))
        #expect(store.words == [bridge, edge, sea] && found(store.table, "かわ").isEmpty)

        // The one to replace is not there any more.
        #expect(store.put(river, replacing: word("やま", "山")))
        #expect(store.words == [bridge, edge, sea, river])

        // It becomes what another one is, which goes.
        let newBridge = word("はし", "橋", time: baseTime + 2)
        #expect(store.put(newBridge, replacing: sea))
        #expect(store.words == [edge, newBridge, river])
        #expect(!store.put(word("橋", "はし"), replacing: edge))
        #expect(store.words == [edge, newBridge, river])
    }

    @Test func whatIsNotValidIsRefused() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let store = await open(folder.file, MemorySealer())
        for refused in [word("東京", "とうきょう"), word("はし", ""), word("はし", "一\n二"), word("", "橋")] {
            #expect(!store.put(refused))
            #expect(store.add([refused]) == 0)
        }
        #expect(store.words.isEmpty && store.table.isEmpty)
    }

    @Test func whatIsNotValidInTheFileIsKept() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let row: [String: Any] = ["reading": "東京", "text": "とうきょう", "kind": 0, "time": 1]
        try folder.write(sealer.seal(contents(version: 1, [row])))
        let other = word("東京", "とうきょう", time: 1)

        let store = await open(folder.file, sealer)
        #expect(store.state == .ready && store.words == [other] && store.table.isEmpty)
        store.put(word("はし", "橋"))
        await store.close()
        let again = await open(folder.file, sealer)
        #expect(again.words == [other, word("はし", "橋")] && found(again.table, "はし") == ["橋"])
    }

    @Test func thereIsAMostThatCanBeRegistered() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let store = await open(folder.file, MemorySealer())
        let many = (0..<WordStore.maxCount - 1).map { word("はし", "語\($0)") }
        #expect(store.add(many) == many.count)
        #expect(store.add([word("かわ", "川"), word("うみ", "海")]) == 1)
        #expect(store.words.count == WordStore.maxCount && store.words.last == word("かわ", "川"))
        #expect(!store.put(word("うみ", "海")))
        #expect(!store.put(word("うみ", "海"), replacing: word("やま", "山")))
        // Neither of these makes one more.
        #expect(store.put(word("かわ", "川", time: baseTime + 1)))
        #expect(store.put(word("うみ", "海"), replacing: many[0]))
        #expect(store.words.count == WordStore.maxCount && store.words.first == word("うみ", "海"))
    }

    @Test func addingCountsWhatIsNew() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let store = await open(folder.file, sealer)
        store.put(word("はし", "橋"))
        let added = store.add([
            word("はし", "橋", time: baseTime + 1), word("かわ", "川"), word("かわ", "川", time: baseTime + 1),
            word("かわ", "川", .text), word("東京", "x"),
        ])
        #expect(added == 2)
        let expected = [word("はし", "橋"), word("かわ", "川"), word("かわ", "川", .text)]
        #expect(store.words == expected)
        await store.close()
        #expect(await open(folder.file, sealer).words == expected)
    }

    @Test func whatIsRemovedIsNotFound() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let store = await open(folder.file, sealer)
        store.add([word("はし", "橋"), word("かわ", "川"), word("うみ", "海")])
        store.remove([word("はし", "橋"), word("うみ", "海"), word("やま", "山")])
        #expect(store.words == [word("かわ", "川")])
        #expect(found(store.table, "はし").isEmpty && found(store.table, "うみ").isEmpty)
        #expect(found(store.table, "かわ") == ["川"])
        await store.close()
        #expect(await open(folder.file, sealer).words == [word("かわ", "川")])
    }

    @Test func whatCouldNotBeSavedGoesWithTheNextChange() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let store = await open(folder.file, sealer)
        sealer.state.withLock { $0.failsSeal = true }
        #expect(store.put(word("はし", "橋")))
        await store.close()
        #expect(store.state == .failed && found(store.table, "はし") == ["橋"])
        #expect(!FileManager.default.fileExists(atPath: folder.file.path))

        sealer.state.withLock { $0.failsSeal = false }
        #expect(store.put(word("かわ", "川")))
        // Without `close`, which would try again by itself.
        try await wait(for: store, to: .ready)
        #expect(store.state == .ready)
        #expect(await open(folder.file, sealer).words == [word("はし", "橋"), word("かわ", "川")])
    }

    @Test func closingTriesOnceMore() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let store = await open(folder.file, sealer)
        sealer.state.withLock { $0.failsSeal = true }
        store.put(word("はし", "橋"))
        await store.close()
        #expect(store.state == .failed)
        sealer.state.withLock { $0.failsSeal = false }
        var changes = 0
        store.onChange = { changes += 1 }
        await store.close()
        #expect(store.state == .ready && changes == 1)
        #expect(await open(folder.file, sealer).words == [word("はし", "橋")])
    }

    @Test func theLastOfManyChangesIsOnDisk() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        let store = await open(folder.file, sealer)
        for i in 0..<200 {
            store.put(word("はし", "語\(i)"))
            if i % 3 == 0 { store.remove([word("はし", "語\(i)")]) }
        }
        await store.close()
        #expect(store.words.count == 133)
        #expect(await open(folder.file, sealer).words == store.words)
    }

    @Test func changesAreToldAndRefusalsAreNot() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let store = WordStore(file: folder.file, sealer: MemorySealer())
        var changes = 0
        store.onChange = { changes += 1 }
        store.start()
        await store.close()
        #expect(changes == 1)
        store.put(word("はし", "橋"))
        #expect(changes == 2)
        store.add([word("かわ", "川")])
        #expect(changes == 3)
        store.remove([word("かわ", "川")])
        #expect(changes == 4)

        store.put(word("はし", "橋"))
        store.put(word("東京", "x"))
        store.add([word("はし", "橋")])
        store.remove([word("やま", "山")])
        store.startAnew()
        store.start()
        await store.close()
        #expect(changes == 4)
    }

    @Test func aFileThatStaysIsWrittenOver() async throws {
        let folder = Folder()
        defer { folder.remove() }
        let sealer = MemorySealer()
        try folder.write(Data("はし".utf8))
        let store = await open(folder.file, sealer)
        #expect(store.state == .unreadable)
        // Nothing can be taken out of the directory, nor put into it.
        #expect(chmod(folder.directory.path, 0o500) == 0)
        store.startAnew()
        try await wait(for: store, to: .failed)
        #expect(store.state == .failed && store.words.isEmpty)
        await store.close()
        // It has made the directory its own again.
        #expect(store.state == .ready)
        let again = await open(folder.file, sealer)
        #expect(again.state == .ready && again.words.isEmpty)
    }

    /// Only the temporary directory is written to, and the keychain not at all.
    @Test(.enabled(if: SecureEnclave.isAvailable))
    func theEnclaveSealsForThisMac() throws {
        let plain = Data("作った文".utf8)
        let sealed = try EnclaveSealer().seal(plain)
        #expect(sealed.range(of: plain) == nil)

        let sealer = EnclaveSealer()
        #expect(try sealer.open(sealed) == plain)
        let again = try sealer.seal(plain)
        #expect(try EnclaveSealer().open(again) == plain)

        func fields(_ data: Data) throws -> [String: Any] {
            try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        }
        let first = try fields(sealed)
        let second = try fields(again)
        #expect(first["sealingKey"] as? Data == second["sealingKey"] as? Data)
        #expect(first["encapsulatedKey"] as? Data != second["encapsulatedKey"] as? Data)

        for name in ["sealingKey", "encapsulatedKey", "ciphertext"] {
            var changed = first
            var bytes = try #require(first[name] as? Data)
            bytes[bytes.count / 2] ^= 0x40
            changed[name] = bytes
            let data = try PropertyListSerialization.data(fromPropertyList: changed, format: .binary, options: 0)
            #expect(throws: (any Error).self) { try EnclaveSealer().open(data) }
        }
    }
}

/// After an update the old process and the new one run at the same time for a moment.
@Suite @MainActor struct TwoWordStoresTests {
    private let folder = Folder()
    private let sealer = MemorySealer()
    private let bridge = word("はし", "橋"), river = word("かわ", "川"), sea = word("うみ", "海")

    /// Two that have read the same file.
    private func openTwo(_ words: [UserWord]) async -> (WordStore, WordStore) {
        let first = await open(folder.file, sealer)
        first.add(words)
        await first.close()
        return (first, await open(folder.file, sealer))
    }

    private func inFile() async -> [UserWord] { await open(folder.file, sealer).words }

    @Test func eachKeepsTheWordsOfTheOther() async {
        defer { folder.remove() }
        let (first, second) = await openTwo([bridge])
        first.put(river)
        await first.close()
        second.put(sea)
        #expect(second.words == [bridge, sea])
        await second.close()
        #expect(second.words == [bridge, river, sea] && found(second.table, "かわ") == ["川"])
        #expect(await inFile() == second.words)

        first.put(word("やま", "山"))
        await first.close()
        #expect(first.words == [bridge, river, sea, word("やま", "山")])
        #expect(await inFile() == first.words)
    }

    @Test func whatOneHasRemovedDoesNotComeBack() async {
        defer { folder.remove() }
        let (first, second) = await openTwo([bridge, river])
        first.remove([bridge])
        await first.close()
        second.put(sea)
        await second.close()
        #expect(second.words == [river, sea] && found(second.table, "はし").isEmpty)
        #expect(await inFile() == [river, sea])

        // The other has not heard of the last one yet, and takes out another. It does not matter that
        // this one has been registered again.
        second.put(word("かわ", "川", time: baseTime + 5))
        await second.close()
        first.remove([river])
        await first.close()
        #expect(first.words == [sea])
        #expect(await inFile() == [sea])
    }

    @Test func theSameWordStaysThereOnce() async {
        defer { folder.remove() }
        let (first, second) = await openTwo([bridge])
        first.put(river)
        await first.close()
        let later = word("かわ", "川", time: baseTime + 5)
        second.put(later)
        second.add([sea, bridge])
        await second.close()
        #expect(second.words == [bridge, later, sea])
        #expect(await inFile() == second.words)
    }

    /// Both have changed the same word into something else. Neither may be lost.
    @Test func whatBothHaveChangedIsThereTwice() async {
        defer { folder.remove() }
        let (first, second) = await openTwo([bridge, river])
        let (edge, chopsticks) = (word("はし", "端"), word("はし", "箸"))
        first.put(edge, replacing: bridge)
        await first.close()
        second.put(chopsticks, replacing: bridge)
        await second.close()
        #expect(second.words == [edge, river, chopsticks])
        #expect(await inFile() == second.words)
    }

    @Test func aRefreshTakesInWhatIsNew() async {
        defer { folder.remove() }
        let (first, second) = await openTwo([bridge])
        var changes = 0
        second.onChange = { changes += 1 }
        let table = second.table
        second.refresh()
        await second.close()
        #expect(changes == 0 && second.table === table)

        first.put(river)
        first.remove([bridge])
        await first.close()
        #expect(second.words == [bridge])
        second.refresh()
        second.refresh()
        await second.close()
        #expect(changes == 1 && second.words == [river] && second.state == .ready)
        #expect(found(second.table, "はし").isEmpty && found(second.table, "かわ") == ["川"])
    }

    @Test func whatItHasWrittenItselfIsNotReadAgain() async {
        defer { folder.remove() }
        let (first, _) = await openTwo([bridge])
        let count = sealer.state.withLock { $0.opened }
        first.put(river)
        first.put(sea)
        first.refresh()
        await first.close()
        #expect(sealer.state.withLock { $0.opened } == count)
    }

    @Test func aRefreshBeforeAnythingHasBeenReadDoesNothing() async {
        defer { folder.remove() }
        _ = await openTwo([bridge])
        let store = WordStore(file: folder.file, sealer: sealer)
        store.refresh()
        await store.close()
        #expect(store.state == .loading && store.words.isEmpty)
    }

    /// The first save brings what the other has done while more changes are already on their way.
    @Test func changesOnTheirWayMeetThoseOfTheOther() async {
        defer { folder.remove() }
        let (first, second) = await openTwo([bridge])
        first.put(river)
        await first.close()
        let mountain = word("やま", "山")
        var lists: [[UserWord]] = []
        second.onChange = { [unowned second] in lists.append(second.words) }
        second.put(sea)
        second.put(mountain)
        second.refresh()
        second.remove([sea])
        await second.close()
        // Nothing goes away for a moment, or comes back.
        #expect(lists == [[bridge, sea], [bridge, sea, mountain], [bridge, mountain], [bridge, river, mountain]])
        #expect(await inFile() == second.words)
    }

    @Test func whatCouldNotBeSavedMeetsWhatTheOtherHasSaved() async {
        defer { folder.remove() }
        let (first, second) = await openTwo([bridge])
        sealer.state.withLock { $0.failsSeal = true }
        second.put(sea)
        second.remove([bridge])
        await second.close()
        #expect(second.state == .failed)
        sealer.state.withLock { $0.failsSeal = false }
        first.put(river)
        await first.close()
        #expect(first.words == [bridge, river])

        // It has something to save, so it leaves the file to the next save.
        second.refresh()
        await withCheckedContinuation { done in
            second.queue.async { DispatchQueue.main.async { done.resume() } }
        }
        #expect(second.state == .failed && second.words == [sea])
        await second.close()
        #expect(second.state == .ready && second.words == [river, sea])
        #expect(await inFile() == second.words)
    }

    /// A later version may write what this one cannot read.
    @Test func whatCannotBeReadIsNotWrittenOver() async throws {
        defer { folder.remove() }
        let (first, second) = await openTwo([bridge])
        let old = try Data(contentsOf: folder.file)
        let new = try sealer.seal(contents(version: 2, []))
        try folder.write(new)
        second.refresh()
        await second.close()
        #expect(second.state == .ready && second.words == [bridge])
        second.put(sea)
        await second.close()
        #expect(second.state == .failed && second.words == [bridge, sea])
        #expect(try Data(contentsOf: folder.file) == new)

        try folder.write(old)
        first.put(river)
        await first.close()
        await second.close()
        #expect(second.state == .ready && second.words == [bridge, river, sea])
        #expect(await inFile() == second.words)
    }

    @Test func aFileThatIsGoneIsWrittenAnew() async throws {
        defer { folder.remove() }
        let (_, second) = await openTwo([bridge, river])
        folder.remove()
        second.refresh()
        await second.close()
        #expect(second.words == [bridge, river] && !FileManager.default.fileExists(atPath: folder.file.path))
        second.put(sea)
        await second.close()
        #expect(await inFile() == [bridge, river, sea])
    }

    @Test func theLimitTakesNothingAway() async {
        defer { folder.remove() }
        let (first, second) = await openTwo((0..<WordStore.maxCount - 1).map { word("はし", "語\($0)") })
        first.put(river)
        await first.close()
        #expect(second.put(sea))
        await second.close()
        #expect(second.words.count == WordStore.maxCount + 1 && second.words.suffix(2) == [river, sea])
        #expect(found(second.table, "かわ") == ["川"] && found(second.table, "うみ") == ["海"])
        #expect(!second.put(word("やま", "山")) && second.add([word("やま", "山")]) == 0)
        #expect(second.put(word("うみ", "海", time: baseTime + 1)))
        await second.close()
        #expect(await inFile().count == WordStore.maxCount + 1)
    }

    /// Saving may take the other long, on a Mac that is busy.
    @Test func whatIsBeingSavedIsNotWrittenOver() async throws {
        defer { folder.remove() }
        let (first, _) = await openTwo([bridge])
        let second = await open(folder.file, sealer, patience: 0.05)
        var other: Lock? = try Lock(folder.directory, patience: 0)
        second.put(sea)
        await second.close()
        #expect(second.state == .failed && second.words == [bridge, sea] && found(second.table, "うみ") == ["海"])
        #expect(await inFile() == [bridge])
        withExtendedLifetime(other) {}
        other = nil
        first.put(river)
        await first.close()
        await second.close()
        #expect(second.state == .ready && second.words == [bridge, river, sea])
        #expect(await inFile() == second.words)
    }

    /// Each has a thread of its own for the file, so they do get in the way of each other. Some give up before the
    /// others are through, and try again.
    @Test(arguments: [2, 0.01]) func manyAtOnceLoseNothing(_ patience: Double) async {
        defer { folder.remove() }
        var stores: [WordStore] = []
        for _ in 0..<4 { stores.append(await open(folder.file, sealer, patience: patience)) }
        var expected = Set<UserWord>()
        for i in 0..<5 {
            for (n, store) in stores.enumerated() {
                let new = word("はし", "語\(n)-\(i)")
                #expect(store.put(new))
                expected.insert(new)
                if i % 2 == 1 {
                    let old = word("はし", "語\(n)-\(i - 1)")
                    store.remove([old])
                    expected.remove(old)
                }
            }
            for store in stores {
                await store.close()
                for _ in 0..<500 where store.state == .failed { await store.close() }
            }
        }
        let words = await inFile()
        #expect(words.count == expected.count && Set(words) == expected)
        for store in stores {
            store.refresh()
            await store.close()
            #expect(store.words == words && store.state == .ready)
        }
    }
}
