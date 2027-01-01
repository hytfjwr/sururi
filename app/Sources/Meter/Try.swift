import Darwin
import Foundation
import SururiCore

/// Types each line of the standard input and shows what comes of it. Nothing is kept.
func tryTyping() throws {
    let session = Session(dictionary: try openDictionary()) { UInt32(clamping: Int(Date().timeIntervalSince1970)) }
    let isTerminal = isatty(STDIN_FILENO) != 0
    if isTerminal {
        print("Type romaji and press Enter to see what is shown while typing, the choices and the conversion. Control-D ends.")
    }
    while true {
        if isTerminal { print("\n> ", terminator: "") }
        guard let line = readLine() else { break }
        // The keys of the terminal's own input method have been converted already.
        guard line.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) else {
            print("Only ASCII characters can be typed here.")
            continue
        }
        if !line.isEmpty { show(line, session) }
    }
    if isTerminal { print() }
}

private func show(_ keys: String, _ session: Session) {
    var committed = ""
    var reply = session.cancel()
    func press(_ key: KeyPress.Key) {
        reply = session.handle(KeyPress(key))
        committed += reply.commit
    }
    func text() -> String { reply.marked.segments.map(\.text).joined() }
    func choices(_ count: Int = 6) -> String {
        switch reply.panel {
        case .hidden, .ways: ""
        case .suggestions(let list, _, _), .candidates(let list, _):
            list.prefix(count).map { $0.text + ($0.isCorrection ? " (corrected)" : "") }.joined(separator: "  ")
        }
    }
    for key in keys.utf8 { press(key == 0x20 ? .space : .character(key)) }
    if !committed.isEmpty { print("committed    \(committed)") }
    print("typing       \(text())")
    if !choices().isEmpty { print("choices      \(choices())") }
    press(.space)
    print("conversion   \(reply.marked.segments.map(\.text).joined(separator: "|"))")
    // The first page of the list of each phrase.
    let phrases = reply.marked.segments.filter { !$0.text.allSatisfy(\.isWhitespace) }
    for (i, phrase) in phrases.enumerated() {
        press(.down)
        print("             \(phrase.text): \(choices(9))")
        press(.up)
        if i + 1 < phrases.count { press(.right) }
    }
    _ = session.cancel()
}
