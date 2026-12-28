import SururiCore
import Testing

@Suite struct SuggestionTests {
    @Test func aMistakeIsCorrected() {
        let t = Typist()
        t.type("arigatpu")
        #expect(t.isSuggesting && t.selected == nil && t.choices.count <= 9)
        t.type("<tab>")
        var tries = 0
        while t.marked != "ありがとう" && tries < 9 {
            t.type("<tab>")
            tries += 1
        }
        #expect(t.marked == "ありがとう" && t.choices[t.selected!].isCorrection && t.focused == 0)
        t.type("<enter>")
        #expect(t.committed == "ありがとう" && t.marked.isEmpty && !t.reply.rows.isEmpty)
    }

    @Test func selectingWraps() {
        let t = Typist()
        t.type("arigatou")
        let kana = t.marked
        let count = t.choices.count
        t.type("<tab>")
        #expect(t.selected == 0)
        for _ in 1..<count { t.type("<down>") }
        #expect(t.selected == count - 1)
        t.type("<space>")
        #expect(t.selected == 0)
        t.type("<S-tab>")
        #expect(t.selected == nil && t.marked == kana && t.isSuggesting)
        t.type("<tab><up>")
        #expect(t.selected == nil)
        t.type("<down><S-space>")
        #expect(t.selected == nil)
    }

    @Test(arguments: ["<bs>", "<esc>", "<del>"])
    func goingBack(key: String) {
        let t = Typist()
        t.type("arigatou<tab>" + key)
        #expect(t.marked == "ありがとう" && t.selected == nil && t.isSuggesting)
    }

    @Test func otherKeys() {
        let t = Typist()
        t.type("arigatou<tab><left>")
        #expect(t.selected == nil && t.reply.marked.cursor == 4 && t.isHidden)
        t.type("<end><tab><f7>")
        #expect(t.marked == "アリガトウ")
    }

    @Test func digitsSelectAndTypingGoesOn() {
        let t = Typist()
        t.type("arigatou<tab>2")
        #expect(t.selected == 1 && t.committed.isEmpty)
        let second = t.marked
        // 0 is typed: it is not one of the numbers.
        t.type("0")
        #expect(t.committed == second && t.marked == "0")
    }

    @Test func aNumberWithoutASuggestionDoesNothing() {
        let t = Typist()
        t.type("arigatpu<tab>")
        let count = t.choices.count
        guard count < 9 else { return }
        t.type("9")
        #expect(t.selected == 0 && t.committed.isEmpty)
    }

    @Test func typingCommitsAndGoesOn() {
        let t = Typist()
        t.type("arigatou<tab>")
        let first = t.marked
        t.type("k")
        #expect(t.committed == first && t.marked == "ｋ" && !t.reply.rows.isEmpty)
    }

    @Test func switchedOff() {
        let off = Typist()
        off.session.settings.suggests = false
        off.type("arigatou")
        #expect(off.isHidden)
        off.type("<tab>")
        #expect(off.marked == "ありがとう" && off.reply.handled)

        let secret = Typist()
        secret.session.isPrivate = true
        secret.type("arigatou")
        #expect(secret.isHidden)

        let middle = Typist()
        middle.type("arigatou<left>")
        #expect(middle.isHidden)
    }
}
