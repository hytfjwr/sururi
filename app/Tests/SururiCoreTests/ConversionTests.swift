import SururiCore
import Testing

@Suite struct ConversionTests {
    let name = "watasinonamaehanakanodesu"

    @Test func convertsASentence() {
        let t = Typist()
        t.type(name + "<space>")
        #expect(t.segments == ["私の", "名前は", "中野です"])
        #expect(t.focused == 0 && t.reply.marked.cursor == 0 && t.isHidden)
        t.type("<enter>")
        #expect(t.committed == "私の名前は中野です" && t.marked.isEmpty && t.isHidden)
    }

    @Test func candidatesWrapAndPage() {
        let t = Typist()
        t.type("hasi<space>")
        let first = t.marked
        t.type("<space>")
        let list = t.choices
        #expect(t.isListing && t.selected == 1 && t.marked == list[1].text && list.count > 18)
        t.type("<up><up>")
        #expect(t.selected == list.count - 1)
        t.type("<down>")
        #expect(t.selected == 0 && t.marked == first)
        t.type("<S-tab>")
        #expect(t.selected == list.count - 1)
        t.type("<tab><pgdn>")
        #expect(t.selected == 9)
        t.type("<pgup><pgup>")
        #expect(t.selected == 0)
        for _ in 0...list.count / 9 { t.type("<pgdn>") }
        #expect(t.selected == list.count - 1)
    }

    @Test func digitsPickFromThePageAndGoOn() {
        let t = Typist()
        t.type(name + "<space><space><pgdn>")
        let third = t.choices.count > 11 ? t.choices[11].text : t.choices[t.selected!].text
        let count = t.choices.count
        t.type(count > 11 ? "3" : "\(t.selected! % 9 + 1)")
        #expect(t.segments[0] == third && t.focused == 1 && t.isHidden)
        // With the panel hidden a digit is typed.
        t.type("3")
        #expect(t.committed == third + "名前は中野です" && t.marked == "3")
    }

    @Test func focusMoves() {
        let t = Typist()
        t.type(name + "<space><right>")
        #expect(t.focused == 1 && t.reply.marked.cursor == 2)
        t.type("<space><right>")
        #expect(t.focused == 2 && t.isHidden)
        t.type("<right>")
        #expect(t.focused == 0)
        t.type("<left>")
        #expect(t.focused == 2)
        t.type("<home>")
        #expect(t.focused == 0)
        t.type("<end>")
        #expect(t.focused == 2)
    }

    @Test func resizingKeepsThePhrasesInFront() {
        let t = Typist()
        t.type(name + "<space><space>")
        let picked = t.marked.prefix(t.segments[0].count)
        t.type("<right><S-left>")
        #expect(t.segments[0] == String(picked) && t.focused == 1 && t.isHidden)
        #expect(t.segments[1] != "名前は" && t.segments.count >= 3)
        t.type("<S-right>")
        #expect(t.segments[0] == String(picked) && t.segments[1] == "名前は")
        t.type("<C-i><C-o>")
        #expect(t.segments[1] == "名前は")
    }

    @Test func resizingStopsAtTheEnds() {
        let t = Typist()
        t.type("ka<space><S-left>")
        #expect(t.segments.count == 1)
        t.type("<S-right>")
        #expect(t.segments.count == 1)
    }

    @Test(arguments: ["<esc>", "<bs>", "<del>", "<C-g>"])
    func goingBackToTheKana(key: String) {
        let t = Typist()
        t.type("kyouha<left><space>" + key)
        #expect(t.marked == "きょうは" && t.reply.marked.cursor == 4 && t.committed.isEmpty)
        #expect(t.reply.marked.segments.map(\.style) == [.typing])
    }

    @Test func typingOnCommits() {
        let t = Typist()
        t.type(name + "<space>k")
        #expect(t.committed == "私の名前は中野です" && t.marked == "ｋ" && !t.reply.rows.isEmpty)
    }

    @Test func eisuCommitsAndKanaDoesNothing() {
        let t = Typist()
        t.type(name + "<space><kana><other>")
        #expect(t.committed.isEmpty && t.focused == 0)
        t.type("<eisu>")
        #expect(t.committed == "私の名前は中野です" && t.reply.mode == .roman)
    }

    /// A reading that is all ASCII: the full-width variant comes second.
    @Test func candidatesOfASCII() {
        let t = Typist()
        t.type("100%<space><space>")
        let texts = t.choices.map(\.text)
        #expect(texts.first == "100%" && texts[1] == "１００％" && Set(texts).count == texts.count)
        #expect(t.marked == "１００％")
    }

    /// Kana and ASCII: the ASCII is in the width of the reading, and the variant comes last.
    @Test func candidatesWithASCII() {
        let t = Typist()
        t.type("sugoi!<space><S-right><space>")
        let texts = t.choices.map(\.text)
        #expect(texts.first == "すごい！" && texts.last == "すごい!" && Set(texts).count == texts.count)
        let u = Typist()
        u.type("100%no<space><space>")
        #expect(u.choices.first?.text == "100%の" && u.choices.last?.text == "１００％の")
    }

    @Test func aLiteralWordIsConvertedAsItIs() {
        let t = Typist()
        t.type("Google<space>")
        #expect(t.marked == "Google")
        t.type("<enter>")
        #expect(t.committed == "Google")
    }
}
