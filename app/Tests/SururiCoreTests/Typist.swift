import Foundation
import SururiCore
import Testing

/// The dictionary that tools/build-dictionary.sh makes.
let dictionary = try! DictionaryFile(
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../build/sururi.dic").standardizedFileURL)

/// The time a session is given. A test moves it by hand.
final class Clock {
    var time: UInt32 = 1_800_000_000
}

/// Types into a session and keeps what came out. Keys are written as they are, and the others in
/// angle brackets: `<space>`, `<S-left>`, `<C-h>`, `<lt>`.
final class Typist {
    let clock = Clock()
    let session: Session
    private(set) var reply: Reply
    private(set) var committed = ""
    /// The same key by key, and with the spaces that the app writes itself.
    private(set) var written: [String] = []
    private(set) var rows: [UInt8] = []

    init(_ settings: Settings = Settings()) {
        let clock = clock
        session = Session(dictionary: dictionary) { clock.time }
        session.settings = settings
        reply = session.cancel()
    }

    @discardableResult
    func type(_ keys: String) -> [Reply] {
        Self.parse(keys).map { press($0) }
    }

    @discardableResult
    func press(_ key: KeyPress) -> Reply {
        let reply = take(session.handle(key))
        if [.space, .character(0x20)].contains(key.key), !key.control, !reply.handled { written.append(" ") }
        return reply
    }

    @discardableResult
    func take(_ reply: Reply) -> Reply {
        self.reply = reply
        committed += reply.commit
        if !reply.commit.isEmpty { written.append(reply.commit) }
        rows += reply.rows
        if !reply.rows.isEmpty {
            #expect(throws: Never.self) { _ = try HistoryRows.count(reply.rows) }
        }
        let length = reply.marked.segments.reduce(0) { $0 + $1.text.utf16.count }
        #expect(reply.marked.cursor >= 0 && reply.marked.cursor <= length)
        return reply
    }

    /// The sentences as the history has them, oldest first.
    func sentences() throws -> [String] {
        let found = try HistoryRows.find([], rows: rows, limit: 100_000)
        var out: [String] = []
        var at = 0
        while at < found.count {
            let length = Int(found.u32(at + 12))
            out.append(String(decoding: found[at + 20..<at + 20 + length], as: UTF8.self))
            at += 20 + length + 8 * Int(found.u32(at + 16))
        }
        return out.reversed()
    }

    /// The text shown inline.
    var marked: String { reply.marked.segments.map(\.text).joined() }
    var segments: [String] { reply.marked.segments.map(\.text) }
    var focused: Int? { reply.marked.segments.firstIndex { $0.style == .focused } }

    /// The choices of the panel, and which is selected.
    var choices: [Choice] {
        switch reply.panel {
        case .hidden, .ways: []
        case .suggestions(let list, _, _), .candidates(let list, _): Array(list)
        }
    }

    var selected: Int? {
        switch reply.panel {
        case .hidden: nil
        case .suggestions(_, let selected, _): selected
        case .candidates(_, let selected): selected
        case .ways(let ways): ways.all.isEmpty ? nil : ways.selected
        }
    }

    /// The other ways to say it, if they are wanted or on show.
    var ways: Ways? { if case .ways(let ways) = reply.panel { ways } else { nil } }

    /// The one that the panel says Tab will select.
    var next: Int? { if case .suggestions(_, _, let next) = reply.panel { next } else { nil } }

    var isHidden: Bool { if case .hidden = reply.panel { true } else { false } }
    var isSuggesting: Bool { if case .suggestions = reply.panel { true } else { false } }
    var isListing: Bool { if case .candidates = reply.panel { true } else { false } }

    static func parse(_ keys: String) -> [KeyPress] {
        let named: [String: KeyPress.Key] = [
            "space": .space, "enter": .enter, "tab": .tab, "bs": .backspace, "del": .delete, "esc": .escape,
            "left": .left, "right": .right, "up": .up, "down": .down, "home": .home, "end": .end, "pgup": .pageUp,
            "pgdn": .pageDown, "f6": .function(6), "f7": .function(7), "f8": .function(8), "f9": .function(9),
            "f10": .function(10), "eisu": .eisu, "kana": .kana, "other": .other,
        ]
        var out: [KeyPress] = []
        var rest = Substring(keys)
        while let c = rest.first {
            rest.removeFirst()
            if c != "<" {
                out.append(KeyPress(c == " " ? .space : .character(c.asciiValue!)))
                continue
            }
            var name = rest.prefix { $0 != ">" }
            rest.removeFirst(name.count + 1)
            var shift = false
            var control = false
            while name.count > 2 && (name.hasPrefix("S-") || name.hasPrefix("C-")) {
                if name.hasPrefix("S-") { shift = true } else { control = true }
                name.removeFirst(2)
            }
            let key = named[String(name)] ?? .character(name == "lt" ? UInt8(ascii: "<") : name.first!.asciiValue!)
            out.append(KeyPress(key, shift: shift, control: control))
        }
        return out
    }
}

/// What is shown after typing.
func shown(_ keys: String, _ settings: Settings = Settings()) -> String {
    let t = Typist(settings)
    t.type(keys)
    return t.marked
}

/// What has been committed after typing.
func committed(_ keys: String) -> String {
    let t = Typist()
    t.type(keys)
    return t.committed
}
