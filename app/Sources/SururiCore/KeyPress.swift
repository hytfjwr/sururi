/// A key as the app layer hands it over. Events with command or option never arrive here.
public struct KeyPress: Equatable, Sendable {
    public enum Key: Equatable, Sendable {
        /// Printable ASCII, as the keyboard layout gives it with shift applied.
        case character(UInt8)
        case space, enter, tab, backspace, delete, escape
        case left, right, up, down, home, end, pageUp, pageDown
        /// F6 to F10.
        case function(Int)
        /// The keys beside the space bar of a Japanese keyboard.
        case eisu, kana
        /// Text that is not ASCII, which only the app can write.
        case foreign
        /// A key that writes nothing and has no meaning here.
        case other
    }

    public var key: Key
    public var shift: Bool
    public var control: Bool

    public init(_ key: Key, shift: Bool = false, control: Bool = false) {
        self.key = key
        self.shift = shift
        self.control = control
    }

    /// The key that a control shortcut stands for while something is being typed, or nil.
    public var alias: KeyPress? {
        guard case .character(let c) = key else { return nil }
        switch Character(Unicode.Scalar(c)).lowercased() {
        case "h": return KeyPress(.backspace)
        case "m": return KeyPress(.enter)
        case "g", "[": return KeyPress(.escape)
        case "n": return KeyPress(.down)
        case "p": return KeyPress(.up)
        case "f": return KeyPress(.right)
        case "b": return KeyPress(.left)
        case "a": return KeyPress(.home)
        case "e": return KeyPress(.end)
        case "d": return KeyPress(.delete)
        case "i": return KeyPress(.left, shift: true)
        case "o": return KeyPress(.right, shift: true)
        case "j": return KeyPress(.function(6))
        case "k": return KeyPress(.function(7))
        case "l": return KeyPress(.function(9))
        case ";": return KeyPress(.function(8))
        case "'": return KeyPress(.function(10))
        default: return nil
        }
    }

    /// The same key in one form only: a space is `.space`, and what is not printable is `.other`.
    var normalized: KeyPress {
        guard case .character(let c) = key, !(0x21...0x7E).contains(c) else { return self }
        return KeyPress(c == 0x20 ? .space : .other, shift: shift, control: control)
    }
}
