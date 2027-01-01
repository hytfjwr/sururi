import AppKit
import Carbon.HIToolbox
import SururiCore
import SururiStore

/// What all text fields share: the dictionary, the history, the settings and the windows.
@MainActor
public final class InputMethod {
    let dictionary: DictionaryFile
    let store: HistoryStore
    let words: WordStore
    let preferences: Preferences
    let choices: any ChoiceWindow
    /// Whether some app takes a password now.
    let isSecure: () -> Bool
    /// The bundle identifier of the app in front.
    let front: () -> String?
    /// Tells whether an app hands on what the person types.
    let keys: KeyWatch
    /// Says a text in other ways. Nil where macOS has nothing for it.
    var maker = WaySupply.maker

    private var history: HistoryWindow?
    private var settings: SettingsWindow?
    /// The window that registers a word.
    private var editor: PreferenceWindow?
    /// The app that was in front before one of the windows with a title.
    private var previous: NSRunningApplication?
    /// Watches for the end of those windows.
    private var closing: (any NSObjectProtocol)?
    /// The field that has the focus.
    private weak var active: Typing?
    /// Sentences from the history on their way into a field.
    private var pasting: [(text: String, typing: Typing)] = []
    var pasteDelay = 0.3
    /// Tells the person that a sentence could not go where it was to go.
    var refuse: () -> Void = { NSSound.beep() }
    /// Puts the window that registers a word on the screen.
    var present: (PreferenceWindow) -> Void = { window in
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
    }
    /// Something has been recorded since the disk was last told to save everything.
    private var hasNews = false

    static var now: UInt32 { UInt32(clamping: Int(Date().timeIntervalSince1970)) }

    /// `keyCount` tells how many keys have gone down since the login, on any keyboard and from any program that may type
    /// for the person. Without it the keys of every app are taken for theirs.
    public convenience init(
        _ dictionary: DictionaryFile, _ store: HistoryStore, _ words: WordStore, _ preferences: Preferences,
        isSecure: @escaping () -> Bool = { IsSecureEventInputEnabled() },
        front: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
        keyCount: (() -> UInt32)? = { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }
    ) {
        let choices = CandidateWindow()
        self.init(dictionary, store, words, preferences, choices: choices, isSecure: isSecure, front: front, keys: KeyWatch(count: keyCount))
        // After the start, which this must not hold up.
        DispatchQueue.main.async { choices.prepare() }
    }

    init(
        _ dictionary: DictionaryFile, _ store: HistoryStore, _ words: WordStore, _ preferences: Preferences,
        choices: any ChoiceWindow, isSecure: @escaping () -> Bool, front: @escaping () -> String?, keys: KeyWatch = .none
    ) {
        self.dictionary = dictionary
        self.store = store
        self.words = words
        self.preferences = preferences
        self.choices = choices
        self.isSecure = isSecure
        self.front = front
        self.keys = keys
        preferences.onChange = { [weak self] in self?.apply() }
        store.onChange = { [weak self] in MainActor.assumeIsolated { self?.settings?.refresh() } }
        words.onChange = { [weak self] in self?.settings?.refresh() }
    }

    /// What the person has typed and registered, as the sessions use it.
    var past: Past {
        var past = store.past
        past.user = words.table
        return past
    }

    private func apply() {
        if store.limits != preferences.limits { store.limits = preferences.limits }
        settings?.refresh()
    }

    // MARK: The menu

    /// What the menu can ask for. The controller has a method for each.
    public enum Action: String, CaseIterable {
        case openHistory, registerWord, toggleRecording, openSettings, openWelcome, openAbout

        var selector: Selector { Selector(rawValue + ":") }

        public static func has(_ selector: Selector?) -> Bool { allCases.contains { $0.selector == selector } }
    }

    public func toggleRecording() { preferences.recordsHistory.toggle() }

    /// `obstacle` is why nothing is recorded in the field that has the focus.
    func menu(_ obstacle: Typing.Obstacle?) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Action) -> NSMenuItem { menu.addItem(withTitle: title, action: action.selector, keyEquivalent: "") }
        _ = add("履歴を探す…", .openHistory)
        _ = add("単語を登録…", .registerWord)
        let records = add("確定した文を記録する", .toggleRecording)
        records.state = preferences.recordsHistory ? .on : .off
        if let note = note(obstacle) {
            menu.addItem(withTitle: note, action: nil, keyEquivalent: "").isEnabled = false
        }
        menu.addItem(.separator())
        _ = add("設定…", .openSettings)
        _ = add("使い方…", .openWelcome)
        _ = add("するりについて", .openAbout)
        return menu
    }

    private func note(_ obstacle: Typing.Obstacle?) -> String? {
        switch store.state {
        case .unreadable, .locked, .failed, .taken: return "履歴を読み書きできません。設定を確かめてください"
        case .loading, .ready: break
        }
        guard preferences.recordsHistory else { return nil }
        switch obstacle {
        case .password: return "パスワードを守るため、いまは記録していません"
        case .excluded: return "このアプリでは記録しません"
        case .unknown: return "どのアプリか分からないため、いまは記録していません"
        case nil: return nil
        }
    }

    // MARK: Windows

    /// `part` is the tab to show, or nil for the one that is open.
    public func openSettings(_ part: SettingsPart? = nil) {
        noteFront()
        if settings == nil {
            let window = SettingsWindow(self)
            window.onClose = { [weak self] in self?.settings = nil }
            settings = window
        }
        if let part { settings?.select(part) }
        settings?.show()
    }

    /// Opens the window that registers `text`. If the dictionary cannot take it, the settings say why.
    func registerWord(_ text: String?) {
        guard words.isLoaded else { return openSettings(.words) }
        noteFront()
        editor?.close()
        let window = WordEditor.window(self, text ?? "")
        window.onClose = { [weak self, weak window] in if self?.editor === window { self?.editor = nil } }
        editor = window
        present(window)
    }

    /// Notes which app gets the focus back. The process has no window of its own to go on with.
    private func noteFront() {
        let front = NSWorkspace.shared.frontmostApplication
        if front != .current { previous = front }
        guard closing == nil else { return }
        // The about window belongs to AppKit, so this is the only way to hear of its end.
        closing = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: nil
        ) { [weak self] note in
            let window = (note.object as? NSWindow).map { ObjectIdentifier($0) }
            MainActor.assumeIsolated { self?.goBack(after: window) }
        }
    }

    /// The app before comes back with the last window that has a title.
    private func goBack(after window: ObjectIdentifier?) {
        let isLast = !NSApp.windows.contains {
            ObjectIdentifier($0) != window && $0.isVisible && $0.styleMask.contains(.titled)
        }
        guard isLast else { return }
        closing.map(NotificationCenter.default.removeObserver)
        closing = nil
        if NSApp.isActive {
            // If that one has quit, the one whose menus are shown is next.
            let next = previous?.isTerminated == false ? previous : NSWorkspace.shared.menuBarOwningApplication
            next?.activate(from: .current)
        }
        previous = nil
    }

    public func openAbout() {
        let credits = """
            変換の辞書は Mozc のオープンソースのデータから、英単語の表は SCOWL から作りました。
            よく一緒に使われる語の表には、Tatoeba の例文（CC BY 2.0 FR）を使っています。
            エンジンは Blood で書き、一部は Mozc のプログラムをもとにしています。
            それぞれのライセンスは、アプリの中の Resources/Licenses にあります。
            """
        noteFront()
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "するり",
            .credits: NSAttributedString(string: credits, attributes: [
                .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor,
            ]),
        ])
    }

    func openHistory(for typing: Typing) {
        history?.hide()
        let window = HistoryWindow(store, dictionary)
        window.onClose = { [weak self] in self?.history = nil }
        window.onPaste = { [weak self, weak typing] text in
            if let typing { self?.paste(text, typing) }
        }
        history = window
        window.show()
    }

    /// The field gets the text when it has the focus again. An app that never took the focus away
    /// does not say so, nor do some others, so after `pasteDelay` it goes there anyway.
    func paste(_ text: String, _ typing: Typing) {
        pasting.append((text, typing))
        DispatchQueue.main.asyncAfter(deadline: .now() + (typing.isActive ? 0 : pasteDelay)) { [weak self] in
            self?.finishPaste()
        }
    }

    private func finishPaste() {
        let all = pasting
        pasting = []
        for (text, typing) in all {
            // An app may have made a new field for the old place. In another app the text has no place, nor
            // where a password is typed.
            let field = active ?? typing
            if !isSecure() && (field === typing || field.isOfSameApp(as: typing)) { field.insert(text) } else { refuse() }
        }
    }

    // MARK: The focus

    func activated(_ typing: Typing) {
        active = typing
        words.refresh()
        guard !pasting.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in self?.finishPaste() }
    }

    func deactivated(_ typing: Typing) {
        if active === typing { active = nil }
    }

    func record(_ rows: [UInt8]) {
        hasNews = true
        store.add(rows)
    }

    /// Before the process ends: what is being typed goes to its field, and all records to the disk. More
    /// keys may come while the disk is at work.
    public func finish() async {
        repeat {
            active?.commit()
            hasNews = false
            await store.close()
            await words.close()
        } while hasNews || active?.isTyping == true
    }
}
