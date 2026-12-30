import AppKit
import SururiCore
import SururiStore
import SururiUI

/// A text field that takes everything, in the middle of the screen.
@MainActor
private final class Field: TextClient {
    private(set) var characters = 0
    func insert(_ text: String) { characters += text.count }
    func mark(_ marked: Marked) {}
    func place(at index: Int) -> TextPlace? {
        let screen = NSScreen.main?.frame ?? .zero
        return TextPlace(NSRect(x: screen.midX + 15 * Double(index % 20), y: screen.midY, width: 1, height: 18))
    }
    var level: Int { 0 }
    var app: String? { "com.example.editor" }
    func select(_ mode: InputMode) {}
}

/// What a process has used of the processor, in milliseconds.
private func cpu() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    func milliseconds(_ t: timeval) -> Double { Double(t.tv_sec) * 1000 + Double(t.tv_usec) / 1000 }
    return milliseconds(usage.ru_utime) + milliseconds(usage.ru_stime)
}

@MainActor
private func event(_ character: String, _ code: UInt16) -> NSEvent {
    NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code)!
}

/// Everything but the connection to another app. The window of choices is open but transparent, so
/// that it does not flicker on the screen.
@MainActor
func measureApp(_ file: URL, _ folder: URL?) async throws {
    NSApp.setActivationPolicy(.accessory)
    let dictionary = try openDictionary()
    let suite = "sururi-meter"
    let preferences = Preferences(UserDefaults(suiteName: suite) ?? .standard)
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let place = folder ?? FileManager.default.temporaryDirectory.appending(path: "sururi-meter-\(getpid())")
    let store = try openStore(place, now: UInt32(Date().timeIntervalSince1970))
    store.start()
    // Another app that takes a password meanwhile would turn off half of what is measured.
    let words = WordStore(file: place.appending(path: "words"), sealer: EnclaveSealer())
    let method = InputMethod(dictionary, store, words, preferences, isSecure: { false }, keyCount: nil)
    for window in NSApp.windows { window.alphaValue = 0 }
    let field = Field()
    let typing = Typing(method, field)
    typing.activate()

    let space = event(" ", 49)
    let enter = event("\r", 36)
    for key in "kyouhaiitenkidesune" { _ = typing.handle(event(String(key), 0)) }
    _ = typing.handle(space)
    say("the first conversion after %.0f ms", age())
    _ = typing.handle(enter)
    guard field.characters > 0 else { throw Unmeasured(description: "nothing came out") }
    await store.flush()
    say("the history of %d records after %.0f ms", store.count, age())

    let clock = ContinuousClock()
    var keys: [Double] = []
    var opening: [Double] = []
    var changing: [Double] = []
    for (i, example) in try examples(file, dictionary).prefix(400).enumerated() {
        for key in example.keys {
            guard case .character(let c) = key.key else { continue }
            let key = event(String(UnicodeScalar(c)), 0)
            keys.append(clock.measure { _ = typing.handle(key) }.milliseconds)
            // The window follows in the next turn of the main queue.
            let wasOpen = NSApp.windows.contains(where: \.isVisible)
            let shown = clock.now
            await turn()
            NSApp.windows.forEach { $0.displayIfNeeded() }
            let time = (clock.now - shown).milliseconds
            guard i < 40 else { continue }
            if NSApp.windows.contains(where: \.isVisible) {
                if wasOpen { changing.append(time) } else { opening.append(time) }
            }
            // A window that changes faster than the screen has to wait for it, which would count.
            try await Task.sleep(for: .milliseconds(17))
        }
        _ = typing.handle(space)
        _ = typing.handle(space)
        await turn()
        _ = typing.handle(enter)
    }
    print("a key: \(spread(keys))")
    print("the window of choices after it, when it opens: \(spread(opening))")
    print("the window of choices after it, when it changes: \(spread(changing))")
    if isLocked { print("The screen is locked, so the window was not really drawn.") }
    await store.flush()
    try await Task.sleep(for: .seconds(3))
    say("memory: %.1f MB", footprint())
    let before = cpu()
    try await Task.sleep(for: .seconds(5))
    say("processor while idle: %.2f ms in 5 seconds", cpu() - before)
    try await waitIfAsked()
    typing.deactivate()
    if folder == nil { try? FileManager.default.removeItem(at: place) }
}

private var isLocked: Bool {
    (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
}

@MainActor
private func turn() async { await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } } }
