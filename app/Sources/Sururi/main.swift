import AppKit
import InputMethodKit
import SururiCore
import SururiStore
import SururiUI

/// The parts that live as long as the process.
@MainActor
enum Sururi {
    private(set) static var method: InputMethod!
    private static var server: IMKServer?

    /// The system starts the process for the first text field, and it stays until the person logs out.
    static func start() throws {
        let bundle = Bundle.main
        guard let id = bundle.bundleIdentifier, let name = bundle.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String,
              let words = bundle.url(forResource: "sururi", withExtension: "dic"),
              let seed = bundle.url(forResource: "history", withExtension: "seed")
        else { throw CocoaError(.fileNoSuchFile) }
        let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Sururi/History", directoryHint: .isDirectory)
        let preferences = Preferences()
        let store = HistoryStore(
            directory: folder, keys: EnclaveKeyKeeper(service: id), seed: [UInt8](try Data(contentsOf: seed)),
            limits: preferences.limits, now: { UInt32(clamping: Int(Date().timeIntervalSince1970)) })
        store.start()
        method = InputMethod(try DictionaryFile(words), store, preferences)
        server = IMKServer(name: name, bundleIdentifier: id)
    }
}

let application = NSApplication.shared
do {
    try Sururi.start()
} catch {
    NSLog("Sururi cannot start: %@", error.localizedDescription)
    exit(1)
}
application.run()
