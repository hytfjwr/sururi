import AppKit
import SururiCore
import SururiEngine
import Testing
@testable import SururiUI

/// In a window that is never shown. Nothing here uses the pasteboard, which is that of the person.
@MainActor
@Suite struct OwnFieldTests {
    @MainActor
    final class Form {
        let desk = Desk()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        let field: OwnField
        let other: OwnField

        init(_ use: Typing.Use = .own, hasLines: Bool = true) {
            field = OwnField(desk.method, use, hasLines: hasLines)
            other = OwnField(desk.method)
            window.isReleasedWhenClosed = false
            for (i, view) in [field, other].enumerated() {
                view.frame = NSRect(x: 0, y: 100 * CGFloat(i), width: 400, height: 100)
                window.contentView?.addSubview(view)
            }
            field.nextKeyView = other
            other.nextKeyView = field
            window.makeFirstResponder(field)
        }

        func type(_ text: String) throws {
            for c in text { field.keyDown(with: try keyEvent(String(c), code: c == " " ? 49 : 0)) }
        }

        func press(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) throws {
            field.keyDown(with: try keyEvent(text, code: code, flags))
        }

        func enter() throws { try press(36, "\r") }
        func left() throws { try press(123, "\u{F702}", [.function, .numericPad]) }
        func backspace() throws { try press(51, "\u{7F}") }
    }

    @Test func japaneseIsWrittenByItself() throws {
        let form = Form()
        try form.type("kyouhatenkidesu")
        #expect(form.field.string == "きょうはてんきです" && form.field.hasMarkedText() && form.field.text.isEmpty)
        try form.type(" ")
        #expect(form.field.string == "今日は天気です")
        try form.enter()
        #expect(form.field.text == "今日は天気です" && !form.field.hasMarkedText())
    }

    @Test func whatIsTypedHereIsNotRecorded() async throws {
        let form = Form()
        try form.type("kyouhatenkidesu ")
        try form.enter()
        await form.desk.store.flush()
        #expect(form.desk.store.count == 0 && form.desk.store.past.recent.size == 0)
        // In a field of an app it is.
        try form.desk.type("kyouhatenkidesu ")
        try form.desk.enter()
        await form.desk.store.flush()
        #expect(form.desk.store.count == 1)
    }

    /// Between two texts the keys are those of any other field.
    @Test func editingKeys() throws {
        let form = Form()
        form.field.text = "あいう"
        try form.left()
        try form.backspace()
        #expect(form.field.text == "あう")
        try form.type("ka")
        try form.enter()
        #expect(form.field.text == "あかう")
        try form.enter()
        #expect(form.field.text == "あか\nう")
        // Inside a text that is being typed they belong to that.
        try form.type("kaki")
        try form.backspace()
        try form.backspace()
        #expect(form.field.string == "あか\nう" && !form.field.hasMarkedText())
    }

    @Test func oneLine() throws {
        let form = Form(hasLines: false)
        var entered = 0
        form.field.onEnter = { entered += 1 }
        try form.type("ka")
        try form.enter()
        #expect(form.field.text == "か" && entered == 0)
        try form.enter()
        #expect(form.field.text == "か" && entered == 1)
        try form.press(36, "\r", .option)
        #expect(form.field.text == "か" && entered == 1)
        form.field.take("き\nく\r\nけ")
        #expect(form.field.text == "かき く け")
    }

    /// Return may be the end of a text with lines too. Then it takes option to begin one.
    @Test func returnAsTheEnd() throws {
        let form = Form()
        var entered = 0
        form.field.endsWithReturn = true
        form.field.onEnter = { entered += 1 }
        form.field.take("一行目\n二行目")
        try form.enter()
        #expect(form.field.text == "一行目\n二行目" && entered == 1)
        try form.press(36, "\r", .option)
        #expect(form.field.text == "一行目\n二行目\n" && entered == 1)
    }

    /// The kana of a reading stay as they are.
    @Test func aReading() async throws {
        let form = Form(.reading, hasLines: false)
        try form.type("juusho ")
        await form.desk.settle()
        #expect(form.field.string == "じゅうしょ" && !form.desk.choices.isOpen)
        try form.press(48, "\t")
        #expect(form.window.firstResponder === form.other && form.field.text == "じゅうしょ")
    }

    @Test func keysAreAReadingToo() throws {
        let form = Form(.reading, hasLines: false)
        for (keys, reading) in [("addr", "addr"), ("sig", "sig"), ("tel", "tel"), ("mail1", "mail1"), ("kk", "kk"), ("hon", "ほん")] {
            form.field.text = ""
            try form.type(keys)
            try form.enter()
            #expect(UserWord.normalized(form.field.text) == reading)
        }
    }

    @Test func tabGoesToTheNextField() throws {
        let form = Form()
        try form.type("ka")
        try form.enter()
        try form.press(48, "\t")
        #expect(form.window.firstResponder === form.other && form.field.text == "か")
    }

    @Test func leavingFinishesTheText() throws {
        let form = Form()
        try form.type("kyou ")
        form.window.makeFirstResponder(form.other)
        #expect(form.field.text == "今日" && !form.field.hasMarkedText())
    }

    @Test func aNewTextReplacesWhatIsTyped() throws {
        let form = Form()
        var edits = 0
        form.field.onEdit = { edits += 1 }
        try form.type("ka")
        #expect(edits >= 2)
        form.field.text = "別の文"
        #expect(form.field.string == "別の文" && !form.field.hasMarkedText())
        try form.type("wo")
        try form.enter()
        #expect(form.field.text == "別の文を")
    }

    @Test func choicesAreShownForIt() async throws {
        let form = Form()
        try form.type("arigatou")
        await form.desk.settle()
        #expect(form.desk.choices.isOpen && !form.desk.choices.texts.isEmpty)
        try form.enter()
        await form.desk.settle()
        #expect(!form.desk.choices.isOpen)
    }

    /// It does not live on because of what types into it.
    @Test func nothingHoldsOnToIt() async throws {
        let desk = Desk()
        weak var gone: OwnField?
        try autoreleasepool {
            let field = OwnField(desk.method)
            field.keyDown(with: try keyEvent("k"))
            field.keyDown(with: try keyEvent("a"))
            let isTyped = field.string == "か"
            #expect(isTyped)
            field.commit()
            gone = field
        }
        // AppKit lets go of a text view a moment later.
        for _ in 0..<200 where gone != nil { try await Task.sleep(for: .milliseconds(20)) }
        let isGone = gone == nil
        #expect(isGone)
    }
}
