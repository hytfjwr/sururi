import AppKit
import InputMethodKit
import SururiCore
import SururiStore
import SururiUI

/// The parts that live as long as the process.
@MainActor
enum Sururi {
    private(set) static var method: InputMethod!
    private static var id = ""
    private static var server: IMKServer?
    private static var welcome: WelcomeWindow?
    /// The system has asked for a field, so somebody types with Sururi.
    static var isInUse = false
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
        self.id = id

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

    /// Whether the person has yet to add Sururi. The first question to the system takes about 50 ms.
    static var isMissing: Bool { InputSources(.main, id: id).source == .absent }

    /// Shows how to add Sururi, and what it can do.
    static func openWelcome() {
        if welcome == nil {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let window = WelcomeWindow(host: InputSources(.main, id: id), method: method, version: version)
            window.onClose = {
                welcome = nil
                // Nobody can type with it yet. The system starts it again when somebody can.
                if isMissing { NSApp.terminate(nil) }
            }
            welcome = window
        }
        welcome?.show()
    }
}

/// Knows whether a person or the system has started the process, and lets it end only when nothing would be lost.
@MainActor
final class Life: NSObject, NSApplicationDelegate {
    /// The system starts it for a text field, only once Sururi has been added, and never brings it to the front.
    /// Otherwise somebody has opened the app to see what comes next.
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if !Sururi.isInUse, NSApp.isActive || Sururi.isMissing { Sururi.openWelcome() }
        }
    }

    /// Somebody has opened the app while it was running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Sururi.openWelcome()
        return false
    }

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
let life = Life()
application.delegate = life
do {
    try Sururi.start()
} catch {
    NSLog("Sururi cannot start: %@", error.localizedDescription)
    exit(1)
}
application.run()
