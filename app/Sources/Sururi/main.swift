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
    private static var signals: (any DispatchSourceSignal)?

    /// The system starts the process for the first text field, and it stays until the person logs out.
    static func start() throws {
        let bundle = Bundle.main
        guard let id = bundle.bundleIdentifier, let name = bundle.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String,
              let dictionary = bundle.url(forResource: "sururi", withExtension: "dic"),
              let seed = bundle.url(forResource: "history", withExtension: "seed")
        else { throw CocoaError(.fileNoSuchFile) }
        let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Sururi", directoryHint: .isDirectory)
        let preferences = Preferences()
        let store = HistoryStore(
            directory: folder.appending(path: "History", directoryHint: .isDirectory), keys: EnclaveKeyKeeper(service: id),
            seed: [UInt8](try Data(contentsOf: seed)), limits: preferences.limits,
            now: { UInt32(clamping: Int(Date().timeIntervalSince1970)) })
        store.start()
        let words = WordStore(file: folder.appending(path: "Words"), sealer: EnclaveSealer())
        words.start()
        method = InputMethod(try DictionaryFile(dictionary), store, words, preferences)
        server = IMKServer(name: name, bundleIdentifier: id)

        // An update ends the process with this signal. It is to end as it does when the person logs out.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        // Not from here: while it waits for the end, the main queue must be able to go on.
        source.setEventHandler {
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        }
        source.resume()
        signals = source
    }
}

/// Lets the process end only when nothing would be lost.
@MainActor
final class Ending: NSObject, NSApplicationDelegate {
    /// Seconds after which a field, a disk or a keychain that does not answer is given up. Deleting from
    /// a large history takes a few, and what has been typed since is written only then. It is less than
    /// `input-method.sh` waits.
    private static let patience = 20.0

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await Sururi.method.finish()
            sender.reply(toApplicationShouldTerminate: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}

let application = NSApplication.shared
let ending = Ending()
application.delegate = ending
do {
    try Sururi.start()
} catch {
    NSLog("Sururi cannot start: %@", error.localizedDescription)
    exit(1)
}
application.run()
