import AppKit
import SururiCore

extension KeyPress {
    /// The key of an event, or nil if it is not a key going down or belongs to a shortcut with
    /// command or option.
    public init?(_ event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags
        if flags.contains(.command) || flags.contains(.option) { return nil }
        let control = flags.contains(.control)
        let key = Self.named[event.keyCode]
            ?? Self.character(control ? event.charactersIgnoringModifiers : event.characters, capsLock: flags.contains(.capsLock))
        self.init(key, shift: flags.contains(.shift), control: control)
    }

    /// The keys that are known by their place.
    private static let named: [UInt16: Key] = [
        36: .enter, 76: .enter, 48: .tab, 49: .space, 51: .backspace, 117: .delete, 53: .escape,
        123: .left, 124: .right, 125: .down, 126: .up, 115: .home, 119: .end, 116: .pageUp, 121: .pageDown,
        97: .function(6), 98: .function(7), 100: .function(8), 101: .function(9), 109: .function(10),
        102: .eisu, 104: .kana,
    ]

    private static func character(_ text: String?, capsLock: Bool) -> Key {
        guard let text, let scalar = text.unicodeScalars.first else { return .other }
        // The yen key of a Japanese keyboard stands where others have the backslash.
        if text == "¥" { return .character(UInt8(ascii: "\\")) }
        guard text.unicodeScalars.count == 1, (0x20...0x7E).contains(scalar.value) else {
            // The keys that write nothing have characters of their own.
            let isText = scalar.value >= 0xA0 && !(0xF700...0xF8FF).contains(scalar.value) || (0x20...0x7E).contains(scalar.value)
            return isText ? .foreign : .other
        }
        var c = UInt8(scalar.value)
        // Upper case has a meaning here, and the lock alone must not give it.
        if capsLock, (0x41...0x5A).contains(c & 0xDF) { c ^= 0x20 }
        return .character(c)
    }
}
