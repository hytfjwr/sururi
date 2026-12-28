import Foundation
import SururiEngine

/// Opening what is on disk. On the queue.
extension HistoryStore {
    func ensureLoaded() {
        guard !disk.loaded else { return }
        do {
            try load()
        } catch StoreError.unreadable {
            disk.problem = .unreadable
        } catch {
            disk.problem = .failed
        }
        disk.loaded = true
        save()
        if live.handedCount >= Self.mergeAt { live.merge() }
        applyLimits()
        report()
        // Loading has freed much more than is in use now.
        malloc_zone_pressure_relief(nil, 0)
    }

    private func load() throws {
        try prepareDirectory()
        guard let current = try Files.map(currentURL) else { return try removeEmptyGenerations() }
        guard let id = Hex.id(String(decoding: current, as: UTF8.self)) else { throw StoreError.unreadable }
        let usable = try keys.keys()
        guard let key = usable.first(where: { $0.id == id }) else { throw StoreError.unreadable }
        var index = IndexBuilder()
        let (generation, damaged) = try Generation.load(directory, key: key, into: &index)
        disk.generation = generation
        disk.damaged = damaged
        live.replaceMain(index.finish(), dropHanded: false)
        removeLeftovers(current: id, usable: usable.map(\.id))
    }

    private func generationIDs() throws -> [[UInt8]] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).compactMap { Hex.id($0) }
    }

    /// Without `current` there are at most the files of a start that did not finish. Files with
    /// records in them mean that `current` has been lost.
    private func removeEmptyGenerations() throws {
        let ids = try generationIDs()
        for id in ids {
            let files = Generation.directory(directory, id)
            if let history = try Files.map(Generation.historyURL(files)), history.count > Format.historyHeader,
               Frame(history, at: Format.historyHeader)?.end != history.count {
                throw StoreError.unreadable
            }
            if let journal = try Files.map(Generation.journalURL(files)), journal.count > Format.journalHeader {
                throw StoreError.unreadable
            }
        }
        for id in ids { try? FileManager.default.removeItem(at: Generation.directory(directory, id)) }
    }

    /// Removes what a crash during a rewrite has left. A key that cannot be read at the moment
    /// keeps its files.
    private func removeLeftovers(current: [UInt8], usable: [[UInt8]]) {
        try? FileManager.default.removeItem(at: currentURL.appendingPathExtension("tmp"))
        try? FileManager.default.removeItem(
            at: Generation.journalURL(Generation.directory(directory, current)).appendingPathExtension("tmp"))
        guard let stored = try? keys.ids(), let ids = try? generationIDs() else { return }
        let unreadable = Set(stored).subtracting(usable)
        for id in ids where id != current && !unreadable.contains(id) {
            try? FileManager.default.removeItem(at: Generation.directory(directory, id))
        }
        for id in usable where id != current { try? keys.remove(id) }
    }
}
