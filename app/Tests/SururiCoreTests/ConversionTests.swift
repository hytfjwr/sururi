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

    /// A wrong reading finds its word, but not in the first place. Where the dictionary has the reading
    /// as well, it is a word like any other.
    @Test(arguments: [("taikukan", "体育館", true), ("hakasekatei", "博士課程", false), ("fuinki", "雰囲気", false)])
    func wrongReadingsAreMarked(keys: String, word: String, isMarked: Bool) throws {
        let t = Typist()
        t.type(keys + "<space><space>")
        let place = try #require(t.choices.firstIndex { $0.text == word })
        #expect(t.choices[place].isCorrection == isMarked && (place == 0) == !isMarked)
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
        t.type("kyouha<left>n<space>" + key)
        #expect(t.marked == "きょうｎは" && t.reply.marked.cursor == 4 && t.committed.isEmpty)
        #expect(t.reply.marked.segments.map(\.style) == [.typing])
        t.type("i")
        #expect(t.marked == "きょうには" && t.reply.marked.cursor == 4)
    }

    /// Words that go together do so as well when the first of them has been committed.
    @Test(arguments: [
        ("amega<space><enter>", "hutta", "雨が", "降った"), ("tewo<space><enter>", "hutta", "手を", "振った"),
        ("dennwaga<space><enter>", "natta", "電話が", "鳴った"), ("rokujini<space><enter>", "okimasu", "六時に", "起きます"),
    ])
    func aCommittedPhraseCounts(front: String, keys: String, before: String, after: String) {
        let t = Typist()
        t.type(front + keys)
        #expect(t.committed == before && t.choices.first?.text == after)
        t.type("<space><enter>")
        #expect(t.committed == before + after)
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

    /// Kana and ASCII: the ASCII is in the width of the reading, and the variant comes late.
    @Test func candidatesWithASCII() {
        let t = Typist()
        t.type("sugoi!<space><S-right><space>")
        let texts = t.choices.map(\.text)
        #expect(texts.first == "すごい！" && texts.suffix(2) == ["すごい!", "sugoi!"] && Set(texts).count == texts.count)
        let u = Typist()
        u.type("100%no<space><space>")
        #expect(u.choices.first?.text == "100%の" && u.choices.last?.text == "１００％の")
    }

    // MARK: The keys

    /// What was typed is among the choices on the first page, with the particles behind a noun in kana.
    @Test(arguments: [
        ("bantoha", "bantoは", "banto"), ("hasi", "hasi", "hasi"), ("konnnitiha", "konnnitiha", "konnnitiha"),
        ("kyouto", "kyouto", "kyouto"), ("rustde", "rustで", "rust"), ("mozcwo", "mozcを", "mozc"), ("Tokyoni", "Tokyoに", "Tokyo"),
        ("osakewo", "osakeを", "osake"), ("nihongodesu", "nihongoです", "nihongo"), ("kaigisuru", "kaigisuru", "kaigisuru"),
        ("neyou", "neyou", "neyou"), ("mita", "mita", "mita"), ("tabemasita", "tabemasita", "tabemasita"),
        ("utukusikatta", "utukusikatta", "utukusikatta"),
    ])
    func theKeysAreAmongTheChoices(keys: String, text: String, head: String) {
        let t = Typist()
        t.type(keys + "<space><space>")
        let texts = t.choices.map(\.text)
        #expect(texts.prefix(9).contains(text) && Set(texts).count == texts.count, "\(texts)")
        for _ in texts where t.marked != text { t.type("<space>") }
        t.type("<enter>")
        #expect(t.committed == text)
        let segment = Record.read(t.rows)[0].segments[0]
        #expect(segment.reading == text.lowercased() && segment.head == head)
    }

    @Test func theKeysOfOnePhraseOfSeveral() {
        let t = Typist()
        t.type("bantohaugoku<space><space>")
        #expect(t.segments.count == 2 && t.choices.prefix(9).contains { $0.text == "bantoは" })
        t.type("<right><space>")
        #expect(t.choices.prefix(9).contains { $0.text == "ugoku" })
        // An edit changes them.
        t.type("<esc><esc>kya<bs>ku<space><space>")
        #expect(t.choices.contains { $0.text.hasSuffix("kiku") || $0.text == "kiku" })
    }

    @Test func aLiteralWordIsConvertedAsItIs() {
        let t = Typist()
        t.type("Google<space>")
        #expect(t.marked == "Google")
        t.type("<enter>")
        #expect(t.committed == "Google")
    }
}
