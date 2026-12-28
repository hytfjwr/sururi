import AppKit
import SururiCore
import SururiUI
import Testing

func keyEvent(
    _ characters: String, code: UInt16 = 0, _ flags: NSEvent.ModifierFlags = [], plain: String? = nil
) throws -> NSEvent {
    try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
        characters: characters, charactersIgnoringModifiers: plain ?? characters, isARepeat: false, keyCode: code))
}

@Suite struct KeyTests {
    @Test func characters() throws {
        #expect(KeyPress(try keyEvent("a")) == KeyPress(.character(0x61)))
        #expect(KeyPress(try keyEvent("A", .shift)) == KeyPress(.character(0x41), shift: true))
        #expect(KeyPress(try keyEvent("¥", code: 93)) == KeyPress(.character(0x5C)))
        #expect(KeyPress(try keyEvent("7", code: 89, .numericPad)) == KeyPress(.character(0x37)))
        for text in ["é", "あ", "ab"] { #expect(KeyPress(try keyEvent(text))?.key == .foreign) }
        for none in ["", "\u{F704}", "\u{F746}", "\u{7F}", "\u{85}"] { #expect(KeyPress(try keyEvent(none))?.key == .other) }
    }

    @Test func theCapsLockChangesNothing() throws {
        #expect(KeyPress(try keyEvent("A", .capsLock))?.key == .character(0x61))
        #expect(KeyPress(try keyEvent("a", [.capsLock, .shift]))?.key == .character(0x41))
        #expect(KeyPress(try keyEvent("1", .capsLock))?.key == .character(0x31))
        #expect(KeyPress(try keyEvent("[", .capsLock))?.key == .character(0x5B))
    }

    @Test func keysByPlace() throws {
        #expect(KeyPress(try keyEvent("\r", code: 36)) == KeyPress(.enter))
        #expect(KeyPress(try keyEvent("\u{3}", code: 76)) == KeyPress(.enter))
        #expect(KeyPress(try keyEvent(" ", code: 49, .shift)) == KeyPress(.space, shift: true))
        #expect(KeyPress(try keyEvent("\u{19}", code: 48, .shift)) == KeyPress(.tab, shift: true))
        #expect(KeyPress(try keyEvent("\u{F702}", code: 123, [.shift, .function, .numericPad])) == KeyPress(.left, shift: true))
        #expect(KeyPress(try keyEvent("\u{F70A}", code: 98, .function)) == KeyPress(.function(7)))
        #expect(KeyPress(try keyEvent("", code: 102)) == KeyPress(.eisu))
        #expect(KeyPress(try keyEvent("", code: 104)) == KeyPress(.kana))
    }

    @Test func shortcuts() throws {
        #expect(KeyPress(try keyEvent("\u{8}", .control, plain: "h")) == KeyPress(.character(0x68), control: true))
        #expect(KeyPress(try keyEvent("\u{8}", .control, plain: "h"))?.alias == KeyPress(.backspace))
        #expect(KeyPress(try keyEvent("\u{1B}", .control, plain: "["))?.alias == KeyPress(.escape))
        #expect(KeyPress(try keyEvent("c", .command)) == nil)
        #expect(KeyPress(try keyEvent("å", .option)) == nil)
    }
}
