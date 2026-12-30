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

    /// The panel says beforehand which one Tab and the down key select. A word that nobody knows is
    /// shown already, so that the second one is next.
    @Test(arguments: [("arigatou", 0), ("arigatpu", 0), ("dufs", 1), ("korehadufs", 1)], ["<tab>", "<down>"])
    func theNextOneIsKnown(typed: (keys: String, next: Int), key: String) {
        let t = Typist()
        t.type(typed.keys)
        #expect(t.selected == nil && t.next == typed.next)
        t.type(key)
        #expect(t.selected == typed.next && t.next == nil)
        t.type("<esc>")
        #expect(t.selected == nil && t.next == typed.next)
    }

    @Test func nothingIsNext() {
        let t = Typist()
        #expect(t.next == nil)
        // The cursor is inside the text, or phrases are converted.
        t.type("arigatou<left>")
        #expect(t.isHidden && t.next == nil)
        t.type("<end><space><space>")
        #expect(t.isListing && t.next == nil)
        var settings = Settings()
        settings.suggests = false
        let quiet = Typist(settings)
        quiet.type("arigatou")
        #expect(quiet.isHidden && quiet.next == nil)
        quiet.type("<tab>")
        #expect(quiet.selected == nil && quiet.marked == "ありがとう")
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
        t.type("dufs<tab>")
        #expect(t.choices.count < 9 && t.selected == 1)
        t.type("9")
        #expect(t.selected == 1 && t.committed.isEmpty)
    }

    /// The history has it in full width, and the dictionary's own suggestion is shown in that width, too.
    @Test(arguments: ["10kai", "100nin", "2026nen", "3ji"])
    func nothingIsSuggestedTwice(keys: String) throws {
        let t = Typist()
        t.session.settings.width.digits = .full
        t.type(keys + "<space><enter>")
        t.session.past.recent = try HistoryIndex.empty.adding(t.rows)
        for end in 1...keys.count {
            t.type("<esc><esc>" + keys.prefix(end))
            let texts = t.choices.map(\.text)
            #expect(Set(texts).count == texts.count, "\(keys.prefix(end)): \(texts)")
        }
    }

    // MARK: What was typed

    /// A word that nobody knows looks like a mistake. What it could have been comes after it.
    @Test(arguments: [("dufs", "dufs"), ("korehadufs", "これはdufs"), ("arigatp", "arigatp"), ("dufswotukattadufs", "dufsをつかったdufs")])
    func whatWasTypedComesFirst(keys: String, text: String) throws {
        let t = Typist()
        t.type(keys)
        #expect(t.marked == text && t.selected == nil)
        try #require(t.choices.count > 1)
        #expect(t.choices[0].text == text && !t.choices[0].isCorrection && t.choices[1].isCorrection)
        #expect(t.choices.count { $0.text == text } == 1 && t.choices.count <= 9)
        // Tab goes to the first one that is something else.
        t.type("<tab>")
        #expect(t.selected == 1 && t.marked == t.choices[1].text)
        t.type("<up>")
        #expect(t.selected == 0 && t.marked == text)
        t.type("<up>")
        #expect(t.selected == nil && t.marked == text)
        t.type("<down>2<down>1<enter>")
        #expect(t.committed == text)
        #expect(Record.read(t.rows).flatMap(\.segments).map(\.text).joined() == text)
    }

    @Test func whatWasTypedCanBeClicked() {
        let t = Typist()
        t.type("dufs")
        t.take(t.session.pick(0))
        #expect(t.committed == "dufs" && t.marked.isEmpty && Record.read(t.rows).map(\.flags) == [0])
    }

    /// It would only say again what is there: one letter is a slip, and the others are no mistake.
    @Test(arguments: ["kyouhaiitenkidsune", "herdr", "kubectl", "typesc", "arigatou", "kyouhagithub", "desu.k"])
    func whatWasTypedIsNotRepeated(keys: String) {
        let t = Typist()
        t.type(keys)
        #expect(!t.choices.contains { $0.text == t.marked && !$0.isUsed }, "\(t.choices.map(\.text))")
    }

    @Test func whatWasTypedInKatakana() {
        let t = Typist()
        t.take(t.session.select(.katakana))
        t.type("korehadufs")
        #expect(t.marked == "コレハdufs")
        if t.choices.first?.isCorrection == false { #expect(t.choices[0].text == "コレハdufs") }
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
