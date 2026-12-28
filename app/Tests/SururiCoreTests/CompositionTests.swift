import SururiCore
import Testing

@Suite struct CompositionTests {
    @Test(arguments: [
        ("kya", "きゃ"), ("nn", "ん"), ("nka", "んか"), ("kka", "っか"), ("ltu", "っ"), ("xtu", "っ"),
        ("-", "ー"), ("kyouha", "きょうは"), ("n", "ｎ"), ("k", "ｋ"), ("sh", "ｓｈ"), ("k1", "k1"),
    ])
    func romaji(keys: String, text: String) {
        #expect(shown(keys) == text)
    }

    @Test func pendingKeysAreCommittedAsTheyWouldEnd() {
        #expect(committed("n<enter>") == "ん")
        #expect(committed("k<enter>") == "k")
        #expect(committed("kan<enter>") == "かん")
    }

    @Test(arguments: [
        ("sh<bs>", "ｓ"), ("sh<bs><bs>", ""), ("kak<bs>", "か"), ("kya<bs>", "き"), ("nka<bs>", "ん"),
        ("kka<bs>", "っ"), ("kya<bs><bs>", ""), ("aiu<left><bs>", "あう"), ("aiu<home><del>", "いう"),
        ("aiu<left><left>e", "あえいう"), ("aiu<home>ka<end>o", "かあいうお"), ("kya<left><del>", "き"),
        ("kya<left><bs>", "ゃ"), ("k<left>ki", "きk"), ("k<left><right>a", "か"), ("aiu<left><right>e", "あいうえ"),
    ])
    func editing(keys: String, text: String) {
        #expect(shown(keys) == text)
    }

    /// The keys that are left behind spell what is left, which F10 shows.
    @Test(arguments: [
        ("kya<bs>", "ki"), ("nka<bs>", "nn"), ("kya<left><del>", "ki"), ("kya<left><bs>", "xya"),
        ("kan<left><right><bs>a", "kaa"), ("nka<left>a", "nnaka"), ("kka<bs>", "ltu"),
    ])
    func keysFollowAnEdit(keys: String, typed: String) {
        let t = Typist()
        t.type(keys + "<f10>")
        #expect(t.marked == typed || (typed == "ltu" && ["xtu", "ltsu", "xtsu"].contains(t.marked)))
    }

    @Test func theCursorIsCountedInUTF16() {
        let t = Typist()
        t.type("aiu<left>")
        #expect(t.reply.marked.cursor == 2)
        t.type("k")
        #expect(t.marked == "あいｋう" && t.reply.marked.cursor == 3)
        t.type("<home>")
        #expect(t.reply.marked.cursor == 0)
    }

    @Test func deletingEverythingEndsTheComposition() {
        let t = Typist()
        t.type("a<bs>")
        #expect(t.marked.isEmpty && t.isHidden && t.reply.handled)
        t.type("<bs>")
        #expect(!t.reply.handled)
        t.type("a<left><del>")
        #expect(t.marked.isEmpty && t.reply.handled)
    }

    @Test(arguments: [
        ("3.14", "3.14"), ("1,000", "1,000"), ("10.", "10。"), ("03-1234", "03-1234"), ("a-1", "あー1"),
        ("3.a", "3。あ"), ("Google", "Google"), ("Wi-Fi", "Wi-Fi"), ("kyouhaGoogle", "きょうはGoogle"),
        ("sugoi!", "すごい！"), ("(", "（"), ("(warai)", "（わらい）"), ("100%", "100%"),
        ("10:30", "10:30"), ("sugoi!?", "すごい！？"),
    ])
    func numbersLiteralsAndWidth(keys: String, text: String) {
        #expect(committed(keys + "<enter>") == text)
    }

    @Test func widthSettings() {
        let t = Typist()
        t.session.settings.width = .init(digits: .full, symbols: .half)
        t.type("100%sugoi!<enter>")
        #expect(t.committed == "１００%すごい!")
        t.type("(1)<enter>")
        #expect(t.committed.hasSuffix("(１)"))
    }

    @Test func katakanaMode() {
        let t = Typist()
        t.take(t.session.select(.katakana))
        t.type("ra-men!")
        #expect(t.marked == "ラーメン！")
        t.type("<kana>")
        #expect(t.marked == "らーめん！" && t.reply.mode == .hiragana && t.session.mode == .hiragana)
    }

    @Test func theModeCanBeSwitchedFromOutside() {
        let t = Typist()
        t.type("ka")
        t.take(t.session.select(.katakana))
        #expect(t.marked == "カ" && t.committed.isEmpty && t.reply.mode == nil)
        t.take(t.session.select(.roman))
        #expect(t.marked.isEmpty && t.committed == "カ" && t.isHidden && !t.rows.isEmpty)
        t.type("ka")
        #expect(t.marked.isEmpty && !t.reply.handled)
        t.take(t.session.select(.hiragana))
        t.type("ka")
        #expect(t.marked == "か")
    }

    @Test func spacesOutsideOfAComposition() {
        let t = Typist()
        t.type("<space>")
        #expect(t.committed == "\u{3000}" && t.reply.handled && t.reply.rows.isEmpty)
        t.type("<S-space>")
        #expect(!t.reply.handled && t.reply.commit.isEmpty)
        t.session.settings.fullWidthSpace = false
        t.type("<space>")
        #expect(!t.reply.handled)
        t.type("<S-space>")
        #expect(t.reply.commit == "\u{3000}")
    }

    @Test func keysThatAreNotTaken() {
        let t = Typist()
        for key in ["<enter>", "<left>", "<tab>", "<esc>", "<del>", "<pgup>", "<other>", "<C-h>", "<f7>"] {
            t.type(key)
            #expect(!t.reply.handled, "\(key)")
        }
        t.type("<eisu>")
        #expect(t.reply.handled && t.reply.mode == .roman)
        t.type("a<space>")
        #expect(!t.reply.handled && t.marked.isEmpty)
        t.type("<kana>a")
        #expect(t.marked == "あ")
    }

    @Test func controlShortcuts() {
        #expect(shown("aiu<C-h>") == "あい")
        #expect(shown("aiu<C-b><C-d>") == "あい")
        #expect(shown("aiu<C-a><C-f>e") == "あえいう")
        #expect(committed("aiu<C-m>") == "あいう")
        #expect(shown("aiu<C-g>") == "")
        #expect(shown("aiu<C-k>") == "アイウ")
        let t = Typist()
        t.type("a<C-z>")
        #expect(t.marked == "あ" && t.reply.handled)
    }

    @Test func otherKeysWhileTyping() {
        let t = Typist()
        t.type("a<up><pgdn><other><kana>")
        #expect(t.marked == "あ" && t.reply.handled)
        t.type("<eisu>")
        #expect(t.committed == "あ" && t.reply.mode == .roman && t.marked.isEmpty)
    }

    @Test func focusLostAndCancel() {
        let t = Typist()
        t.type("aiu")
        t.take(t.session.commit())
        #expect(t.committed == "あいう" && t.marked.isEmpty)
        t.type("aiu")
        t.take(t.session.cancel())
        #expect(t.committed == "あいう" && t.marked.isEmpty)
        #expect(t.take(t.session.commit()).commit.isEmpty)
    }

    /// What is too long to be converted at once is committed on the way.
    @Test func aLongReadingIsNeverLost() {
        for (keys, text) in [("ka", "か"), ("nn", "ん"), ("kya", "きゃ"), ("1", "1")] {
            let t = Typist()
            for _ in 0..<300 { t.type(keys) }
            #expect(!t.committed.isEmpty && t.marked.utf16.count <= DictionaryFile.maxReading)
            #expect(t.committed + t.marked == String(repeating: text, count: 300), "\(keys)")
            t.type("<space>")
            #expect(!t.segments.isEmpty)
        }
        // Not even when the last key always waits for the next one.
        let t = Typist()
        for _ in 0..<700 { t.type("x") }
        #expect(!t.committed.isEmpty && (t.committed + t.marked).count == 700)
    }
}
