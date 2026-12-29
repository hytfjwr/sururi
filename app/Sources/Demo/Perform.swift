import AppKit
import CryptoKit
import SururiCore
import SururiEngine
import SururiStore
@testable import SururiUI

/// One step of demo.json. The form is described in main.swift.
private struct Step: Encodable {
    struct Part: Encodable { var text: String, style: String }
    struct Choices: Encodable {
        struct Row: Encodable { var text: String, mark: String? }
        var kind: String, selected: Int?, count: Int, rows: [Row]
    }
    struct Search: Encodable {
        struct Row: Encodable { var text: String, date: String, found: [[Int]] }
        var shown: String, keys: String, selected: Int?, rows: [Row]
    }
    var scene: String, at: Int, `for`: Int, key: String, committed: String, text: String
    var marked: [Part], choices: Choices?, search: Search?
}

private struct Record: Encodable {
    struct Scene: Encodable { var id: String, caption: [String: String], meaning: [String: String] }
    var duration = 0
    var scenes: [Scene]
    var steps: [Step] = []
}

/// A key that lives as long as the process.
private final class OneKey: KeyKeeper {
    private let key = DataKey.random()
    func ids() throws -> [[UInt8]] { [key.id] }
    func keys() throws -> [DataKey] { [key] }
    func create() throws -> DataKey { key }
    func remove(_ id: [UInt8]) throws {}
}

private struct Failure: Error { var what: String }

/// One of the pictures that are made at the same time.
@MainActor
private struct Print {
    let language: Language
    let look: String
    let appearance: NSAppearance?
    let movie = Movie(Look.size)

    /// Made once: each keeps its frames.
    static let all: [Print] = Language.allCases.flatMap { language in
        [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)].map {
            Print(language: language, look: $0.0, appearance: NSAppearance(named: $0.1))
        }
    }

    var name: String { "\(language.rawValue)-\(look).png" }
}

@MainActor
private final class Performance {
    let stage = Stage()
    let typing: Typing
    let method: InputMethod
    let store: HistoryStore
    let dictionary: DictionaryFile
    let folder: URL
    private var search: HistoryWindow?
    private(set) var record: Record

    init(_ dictionary: DictionaryFile, _ store: HistoryStore, _ preferences: Preferences, into folder: URL) {
        self.dictionary = dictionary
        self.store = store
        self.folder = folder
        // Never started, so there is nothing in it and it reads no file.
        let words = WordStore(file: folder.appending(path: "words"), sealer: EnclaveSealer())
        method = InputMethod(dictionary, store, words, preferences, choices: stage.choices, isSecure: { false }, front: { nil })
        typing = Typing(method, stage.field)
        record = Record(scenes: story.map { scene in
            .init(id: scene.id, caption: Dictionary(uniqueKeysWithValues: scene.caption.map { ($0.key.rawValue, $0.value) }),
                  meaning: ["en": scene.meaning])
        })
    }

    func play() async throws {
        typing.activate()
        var lines: [String] = []
        for scene in story {
            stage.scene = scene
            stage.keys = []
            try take(nil, for: 350)
            for beat in scene.beats {
                for (i, key) in beat.keys.enumerated() {
                    stage.keys.append(key)
                    try await press(key)
                    let isLast = i == beat.keys.count - 1
                    try take(key, for: isLast ? beat.rest : beat.pace)
                    // Where English and Japanese stand side by side, before the conversion.
                    if scene.id == "mixed", isLast, case .character = key { try keepStill() }
                    if scene.id == "history", isLast, key == .down { try keepWindow() }
                }
            }
            lines.append(scene.result)
            guard stage.field.text == lines.joined(separator: "\n") else {
                throw Failure(what: "\(scene.id) wrote \(stage.field.text)")
            }
            if scene.id != story.last?.id {
                // The input method leaves an Enter with nothing to commit to the app.
                guard !typing.handle(try event(.enter)) else { throw Failure(what: "Enter was taken") }
                stage.field.view.insertNewline(nil)
                lines = [lines.joined(separator: "\n")]
                stage.field.committed = ""
            }
        }
    }

    private func press(_ key: Key) async throws {
        if key == .menu {
            typing.commit()
            let window = HistoryWindow(store, dictionary)
            window.onClose = { [weak self] in self?.stage.show(nil) }
            window.onPaste = { [weak self] text in
                self?.search = nil
                if let self { method.paste(text, typing) }
            }
            search = window
            stage.show(window.view)
            window.open()
        } else if let search {
            search.key(try event(key))
        } else {
            guard typing.handle(try event(key)) else { throw Failure(what: "\(key.name) was not taken") }
        }
        await search?.model.searching?.value
        // The window of choices follows in the next turn of the main queue, and so does pasting.
        for _ in 0..<2 { await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } } }
    }

    private func event(_ key: Key) throws -> NSEvent {
        let (text, code): (String, UInt16) = switch key {
        case .character(let c): (String(c), 0)
        case .space: (" ", 49)
        case .tab: ("\t", 48)
        case .enter: ("\r", 36)
        case .down: ("\u{F701}", 125)
        case .menu: ("", 0)
        }
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)
        else { throw Failure(what: "no event") }
        return event
    }

    // MARK: What is written

    private func draw(_ print: Print) throws -> CGImage {
        stage.language = print.language
        stage.appearance = print.appearance
        stage.layoutSubtreeIfNeeded()
        stage.redraw()
        return try Movie.draw(stage)
    }

    private func take(_ key: Key?, for milliseconds: Int) throws {
        for print in Print.all { try print.movie.add(draw(print), milliseconds: milliseconds) }
        record.steps.append(step(key, milliseconds))
        record.duration += milliseconds
        stage.field.committed = ""
    }

    private func keepStill() throws {
        for print in Print.all { try Movie.png(draw(print)).write(to: folder.appending(path: "still-" + print.name)) }
    }

    /// The window that searches the history by itself, for the site.
    private func keepWindow() throws {
        guard let search else { throw Failure(what: "the history is not open") }
        for print in Print.all where print.language == .ja {
            stage.appearance = print.appearance
            search.view.redraw()
            try Movie.png(Movie.draw(search.view)).write(to: folder.appending(path: "history-\(print.look).png"))
        }
    }

    private func step(_ key: Key?, _ milliseconds: Int) -> Step {
        let field = stage.field
        let marked = field.marked.segments.map { segment in
            let style = switch segment.style {
            case .typing: "typing"
            case .phrase: "phrase"
            case .focused: "focused"
            }
            return Step.Part(text: segment.text, style: style)
        }
        return Step(
            scene: stage.scene.id, at: record.duration, for: milliseconds, key: key?.name ?? "", committed: field.committed,
            text: field.text, marked: marked, choices: choices, search: found)
    }

    private var choices: Step.Choices? {
        let (kind, count): (String, Int)
        switch stage.choices.panel {
        case nil, .hidden: return nil
        case .suggestions(let list, _, _): (kind, count) = ("suggestions", list.count)
        case .candidates(let list, _): (kind, count) = ("candidates", list.count)
        }
        let content = stage.choices.view.content
        return .init(kind: kind, selected: content.selected, count: count, rows: content.rows.map { row in
            .init(text: row.text, mark: row.tag.map { $0 == .correction ? "correction" : "used" })
        })
    }

    private var found: Step.Search? {
        guard let search, search.isOpen else { return nil }
        let list = search.view.list
        return .init(
            shown: search.model.query.shown, keys: search.model.query.query, selected: search.model.selection,
            rows: search.model.sentences.map { sentence in
                .init(
                    text: sentence.text, date: list.date(sentence).spoken,
                    found: sentence.marks.map { [$0.lowerBound, $0.upperBound].map { $0.utf16Offset(in: sentence.text) } })
            })
    }

    func write() throws {
        for print in Print.all {
            let data = try print.movie.file()
            try data.write(to: folder.appending(path: "demo-" + print.name))
            Swift.print("demo-\(print.name): \(print.movie.count) frames, \(data.count / 1000) KB")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(record).write(to: folder.appending(path: "demo.json"))
        Swift.print("\(record.steps.count) steps in \(Double(record.duration) / 1000) seconds")
    }
}

extension NSView {
    /// Views that have been drawn in one look are to be drawn again in the other.
    fileprivate func redraw() {
        needsDisplay = true
        subviews.forEach { $0.redraw() }
    }
}

@MainActor
func perform(into folder: URL) async throws {
    let build = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../build").standardizedFileURL
    let dictionary = try DictionaryFile(build.appending(path: "sururi.dic"))
    let suite = "sururi-demo"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    guard let defaults = UserDefaults(suiteName: suite) else { throw Failure(what: "no settings") }
    let place = FileManager.default.temporaryDirectory.appending(path: "sururi-demo-\(getpid())", directoryHint: .isDirectory)
    defer {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: place)
    }
    let now = UInt32(Date().timeIntervalSince1970)
    let store = HistoryStore(directory: place, keys: OneKey(), seed: [], now: { now })
    for sentence in past {
        let session = Session(dictionary: dictionary) { now - UInt32(sentence.hours) * 3600 }
        var text = ""
        for key in sentence.keys.utf8.map({ KeyPress(.character($0)) }) + [KeyPress(.space), KeyPress(.enter)] {
            let reply = session.handle(key)
            text += reply.commit
            store.add(reply.rows)
        }
        guard text == sentence.text else { throw Failure(what: "the past has \(text)") }
    }
    store.start()
    await store.flush()

    let performance = Performance(dictionary, store, Preferences(defaults), into: folder)
    try await performance.play()
    try performance.write()
}
