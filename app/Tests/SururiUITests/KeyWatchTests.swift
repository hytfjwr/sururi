import AppKit
import SururiEngine
import Testing
@testable import SururiStore
@testable import SururiUI

/// A keyboard, and macOS that counts its keys. What it tells is up to `lag` seconds old.
@MainActor
private final class Keyboard {
    private(set) var time = 1000.0
    private let lag: Double
    /// When keys went down that have not been told yet.
    private var pressed: [Double] = []
    private var told: UInt32
    private(set) lazy var watch = KeyWatch(count: { [unowned self] in count }, now: { [unowned self] in time })

    init(lag: Double = 0.65, since count: UInt32 = 50_000) { (self.lag, told) = (lag, count) }

    private var count: UInt32 {
        let until = lag == 0 ? time : (time / lag).rounded(.down) * lag
        let known = pressed.prefix { $0 <= until }.count
        pressed.removeFirst(known)
        told &+= UInt32(known)
        return told
    }

    func wait(_ seconds: Double) { time += seconds }

    /// A key goes down, on its way to some app.
    func press() { pressed.append(time) }

    /// A key comes from an app that has not been pressed. Returns whether the app is trusted.
    @discardableResult
    func make(_ app: String, _ text: String = "k", counts: Bool = true, isRepeat: Bool = false, at time: Double? = nil) throws -> Bool {
        let trusts = watch.trusts(try event(text, isRepeat: isRepeat, at: time), in: app)
        if !counts { watch.excuse() }
        return trusts
    }

    /// And one that has.
    @discardableResult
    func type(_ app: String, counts: Bool = true) throws -> Bool {
        press()
        return try make(app, counts: counts)
    }

    func event(_ text: String, code: UInt16 = 0, isRepeat: Bool = false, at time: Double? = nil) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: time ?? self.time, windowNumber: 0, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: isRepeat, keyCode: code))
    }
}

/// Numbers that look random and are the same each time.
private struct Dice: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}

@MainActor
@Suite struct KeyWatchTests {
    /// However somebody types, however slow the app is, and whatever else the keyboard is used for.
    @Test(arguments: [0, 0.3, 0.65, 1.0], [1, 2, 3, 4, 5] as [UInt64])
    func somebodyTypes(lag: Double, seed: UInt64) throws {
        let keyboard = Keyboard(lag: lag)
        var dice = Dice(state: seed)
        var typed: [String: Int] = [:], trusted: Set<String> = []
        var app = "editor"
        func type(counts: Bool = true) throws {
            typed[app, default: 0] += 1
            if try keyboard.make(app, counts: counts) { trusted.insert(app) } else { #expect(!trusted.contains(app) && typed[app]! < 60) }
        }
        for _ in 0..<3000 {
            keyboard.wait(.random(in: 0.05...0.25, using: &dice))
            switch Int.random(in: 0..<100, using: &dice) {
            case 0: keyboard.wait(.random(in: 2...200, using: &dice))
            case 1: app = ["editor", "mail", "browser"].randomElement(using: &dice)!
            // A shortcut, of which the input method does not hear.
            case 2...5: keyboard.press()
            case 6...11:
                // Nothing comes of this one, and then some apps try it once more.
                keyboard.press()
                try type(counts: false)
                if Bool.random(using: &dice) {
                    keyboard.wait(0.001)
                    try type(counts: false)
                }
            case 12...13:
                // The app is busy, and hands them on when it is not.
                let count = Int.random(in: 2...12, using: &dice)
                for _ in 0..<count {
                    keyboard.press()
                    keyboard.wait(.random(in: 0.05...0.2, using: &dice))
                }
                for _ in 0..<count {
                    keyboard.wait(0.001)
                    try type()
                }
            default:
                keyboard.press()
                try type()
            }
        }
        #expect(trusted.count == 3 && keyboard.watch.proof == 8)
    }

    @Test(arguments: [0, 50_000, .max - 5] as [UInt32])
    func itTakesTwoWords(count: UInt32) throws {
        let keyboard = Keyboard(since: count)
        var keys = 1
        while try !keyboard.type("editor") {
            keyboard.wait(0.12)
            keys += 1
        }
        #expect(keys <= 15)
        // A night changes nothing.
        keyboard.wait(40_000)
        #expect(try keyboard.type("editor"))
    }

    /// Also before the person has typed anything since the login.
    @Test(arguments: [0.0001, 0.05, 0.4, 2, 10], [0, 50_000] as [UInt32])
    func anAppMakesThemUp(pause: Double, count: UInt32) throws {
        let keyboard = Keyboard(since: count)
        for i in 0..<2000 {
            #expect(try !keyboard.make("game", counts: i % 3 != 0, isRepeat: i % 5 == 0))
            keyboard.wait(pause)
        }
    }

    /// The keys that go to one app are no proof for another, and that one takes nothing away.
    @Test(arguments: [1, 3, 200], [1, 90])
    func somebodyTypesElsewhere(each: Int, names: Int) throws {
        let keyboard = Keyboard()
        for _ in 0..<30 {
            try keyboard.type("editor")
            keyboard.wait(0.14)
        }
        for i in 0..<1000 {
            for j in 0..<each {
                keyboard.wait(0.0001)
                #expect(try !keyboard.make("game \(j % names)"))
            }
            #expect(try keyboard.type("editor", counts: i % 7 != 0))
            keyboard.wait(i % 90 == 0 ? 5 : 0.14)
        }
        #expect(keyboard.watch.proof == 8)
    }

    /// Two that have both been typed in before: neither gets much out of the keys of the other.
    @Test func bothHaveBeenTypedIn() throws {
        let keyboard = Keyboard()
        for app in ["game", "editor"] {
            for _ in 0..<30 {
                try keyboard.type(app)
                keyboard.wait(0.14)
            }
        }
        var made = 0
        for _ in 0..<2000 {
            try keyboard.type("editor")
            if try keyboard.make("game") { made += 1 }
            keyboard.wait(0.14)
        }
        #expect(made <= 2 * KeyWatch.most)
    }

    /// An app in which somebody does type gets no more keys in than somebody could type within a moment, and has it
    /// harder after that.
    @Test func anAppAddsKeys() throws {
        let keyboard = Keyboard()
        func type(_ count: Int) throws -> Bool {
            for _ in 0..<count {
                try keyboard.type("editor")
                keyboard.wait(0.15)
            }
            return try keyboard.type("editor")
        }
        #expect(try type(20))
        keyboard.wait(1)
        let made = try (0..<3000).count { _ in
            keyboard.wait(0.0001)
            return try keyboard.make("editor")
        }
        #expect(made <= KeyWatch.most)
        for _ in 0..<100 {
            keyboard.wait(4)
            #expect(try !keyboard.make("editor"))
        }
        keyboard.wait(4)
        #expect(try !type(40))
        #expect(try type(40))
    }

    /// The same key again is no other one. But what looks like it and is another one counts.
    @Test func theSameKeyAgain() throws {
        let keyboard = Keyboard()
        for _ in 0..<20 {
            try keyboard.type("editor")
            keyboard.wait(0.15)
        }
        keyboard.wait(1)
        try keyboard.type("editor")
        for _ in 0..<500 {
            keyboard.wait(0.03)
            #expect(try keyboard.make("editor", isRepeat: true))
        }
        let time = keyboard.time
        #expect(try (0..<500).count { try keyboard.make("editor", $0 % 2 == 0 ? "a" : "i", at: time) } <= KeyWatch.most)
        #expect(try !keyboard.make("editor", "u", isRepeat: true))
    }

    @Test func nobodyCounts() throws {
        let keyboard = Keyboard()
        for _ in 0..<100 { #expect(KeyWatch.none.trusts(try keyboard.event("k"), in: "editor")) }
    }

    // MARK: In a field

    /// Puts keys into a field. Those that are not `real` have been made up by its app.
    private func type(_ text: String, _ typing: Typing, _ keyboard: Keyboard, real: Bool = true) throws {
        let codes: [Character: UInt16] = [" ": 49, "\t": 48, "\r": 36, "\u{1B}": 53]
        for c in text {
            keyboard.wait(real ? 0.12 : 0.001)
            if real { keyboard.press() }
            _ = typing.handle(try keyboard.event(String(c), code: codes[c] ?? 0))
        }
    }

    @Test func anAppSeesNothingFromElsewhere() async throws {
        let keyboard = Keyboard()
        let desk = Desk(keys: keyboard.watch)
        try await desk.register("めあど", "hanako@example.com", .text)
        try await desk.register("ろぼ", "RoboCo")
        try type("kaigiwohajimemasu \rnyororimosse\rnyororimosse\r", desk.typing, keyboard)
        await desk.store.flush()
        let count = desk.store.count
        #expect(count >= 2)

        let game = FakeField()
        game.app = "com.example.game"
        let other = Typing(desk.method, game)
        other.activate()
        for _ in 0..<20 { try type("kaigi\t\t\rmeado\t\rrobo\t\rnyororim\t\t\r\u{1B}", other, keyboard, real: false) }
        let seen = game.calls.map { call in
            switch call {
            case .insert(let text), .mark(let text): text
            case .select: ""
            }
        }
        #expect(seen.contains("かいぎ"))
        for word in ["始め", "hanako", "RoboCo", "もっせ"] { #expect(!seen.contains { $0.contains(word) }, "\(word)") }
        // Nor does it get anything into the history.
        await desk.store.flush()
        #expect(desk.store.count == count)

        // The person goes on where they were, and everything is there.
        try type("nyororim\t\rmeado\t\r", desk.typing, keyboard)
        #expect(desk.field.text.hasSuffix("にょろりもっせhanako@example.com"), "\(desk.field.text)")
    }

    @Test func theHistoryComesWithTheFirstWords() async throws {
        let keyboard = Keyboard()
        let desk = Desk(keys: keyboard.watch)
        try type("otukaresamadesu\rnyororimosse\r", desk.typing, keyboard)
        let field = FakeField()
        field.app = "com.example.mail"
        let mail = Typing(desk.method, field)
        try type("otukaresamadesu\rnyororimo", mail, keyboard)
        await desk.settle()
        #expect(desk.choices.texts.first == "にょろりもっせ")
        try type("\r", mail, keyboard)
        await desk.store.flush()
        #expect(desk.store.count >= 3)
    }

    /// A key that is held down comes many times, and macOS counts it once.
    @Test func aKeyIsHeldDown() throws {
        let keyboard = Keyboard()
        let desk = Desk(keys: keyboard.watch)
        try type("otukaresamadesu\rnyororimosse\rnyororimosse", desk.typing, keyboard)
        for i in 0..<200 {
            keyboard.wait(0.03)
            if i == 0 { keyboard.press() }
            _ = desk.typing.handle(try keyboard.event("\u{7F}", code: 51, isRepeat: i > 0))
        }
        #expect(desk.field.marked.isEmpty)
        keyboard.wait(5)
        try type("nyororim\t", desk.typing, keyboard)
        #expect(desk.field.marked.segments.map(\.text) == ["にょろりもっせ"])
    }

    /// Those of Sururi's own get their keys from macOS alone.
    @Test func inAWindowOfSururi() async throws {
        let keyboard = Keyboard()
        let desk = Desk(keys: keyboard.watch)
        try await desk.register("めあど", "hanako@example.com", .text)
        let field = FakeField()
        try type("meado\t\r", Typing(desk.method, field, .own), keyboard, real: false)
        #expect(field.text == "hanako@example.com")
    }
}
