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
        ("kya<left><bs>", "ゃ"), ("kyouhak<left>ki", "きょうはきk"), ("k<left><right>a", "か"), ("aiu<left><right>e", "あいうえ"),
    ])
    func editing(keys: String, text: String) {
        #expect(shown(keys) == text)
    }

    /// F10 shows the keys that were typed for what is left. For a part of a kana those are the usual ones.
    @Test(arguments: [
        ("kya<bs>", "ki"), ("nka<bs>", "n"), ("kya<left><del>", "ki"), ("kya<left><bs>", "xya"),
        ("kan<left><right><bs>a", "kaa"), ("nka<left>a", "naka"), ("kka<bs>", "k"), ("tta<left><left>", "tta"),
    ])
    func keysFollowAnEdit(keys: String, typed: String) {
        #expect(shown(keys + "<f10>") == typed)
    }

    /// Whatever kana the keys have become on the way, they are what was typed. Without the look for
    /// English words F10 is the way to write one.
    @Test(arguments: [true, false])
    func functionKeysShowTheKeysThatWereTyped(findsEnglish: Bool) {
        var settings = Settings()
        settings.findsEnglish = findsEnglish
        for word in [
            "apple", "attribute", "little", "thinkpad", "commit", "committee", "ttimeline", "unnecessary", "connect", "nn", "n",
            "hh", "kkk", "tty", "sudo", "xtu", "http", "annotation", "kitte", "kinnnen", "onnna", "zzz", "wwwwww",
        ] {
            #expect(shown(word + "<f10>", settings) == word)
            #expect(shown(word + "<left><home><end><f10>", settings) == word)
            #expect(shown(word + "<space><esc><f10>", settings) == word)
            let wide = String(String.UnicodeScalarView(word.unicodeScalars.map { Unicode.Scalar($0.value + 0xFEE0)! }))
            #expect(shown(word + "<f9>", settings) == wide)
        }
        #expect(shown("thinkPad<f10>", settings) == "thinkPad")
        #expect(shown("preventDefault<f10>", settings) == "preventDefault")
    }

    /// Each of them leans on the key behind it.
    @Test(arguments: [
        ("yattta<bs>ta", "やっった"), ("yattta<bs>", "やっっ"), ("yatttta<left>i<enter>", "やっっっいた"), ("yatttta<left><left>i", "やっっいった"),
        ("attttta<home><end><bs><bs>", "あっっっ"), ("nntta<left>", "んった"),
    ])
    func severalSmallTsu(keys: String, text: String) {
        let t = Typist()
        t.type(keys)
        #expect(t.committed + t.marked == text)
    }

    /// What the cursor has passed stays what it is, whatever is typed or done after that.
    @Test(arguments: [
        ("mina<left>n<end><space>", "みんな"), ("mina<left>n<end>de", "みんなで"), ("hoya<left>n<end>de", "ほんやで"),
        ("hoya<left>n<end><f7>", "ホンヤ"), ("hoya<left>n<end><f10>", "honya"), ("kai<left>n<end>na", "かんいな"),
        ("siai<left><left>n<end>de", "しんあいで"), ("kan<left>k<end>i", "かkんい"), ("kan<left>k<end>de", "かkんで"),
        // The cursor right behind っ.
        ("katte<left><f7>", "カッテ"), ("gakkou<left><left><space>", "学校"), ("zassi<left><space>", "雑誌"), ("katt<bs><f6>", "かっ"),
        ("matte<left><left><f7>", "マッテ"), ("kitte<left>i", "きっいて"),
        // The width of marks.
        ("sugoi!<left>a", "すごいあ！"), ("(warai)<home>a", "あ（わらい）"), ("(warai)<space><esc>to", "（わらい）と"),
        ("ka,ki<left><left>ku", "かく、き"), ("[ka]<home><end>", "「か」"), ("10.5<left><left><del>", "105"), ("3.5<home><end>a", "3.5あ"),
        ("github.com<home><end>ni", "github.comに"), ("sugoi!!<left><left><end>a", "すごい！！あ"),
    ])
    func whatTheCursorHasPassedStays(keys: String, text: String) {
        #expect(shown(keys) == text)
    }

    /// Going through きゃ does not change how it was spelled. An edit in its middle does.
    @Test(arguments: [
        ("kya<left><right>", "kya"), ("kyakya<left><left><left>", "kyakya"), ("syasya<home><right><end>", "syasya"),
        ("kkya<left><left><right>", "kkya"), ("kya<left><left><right>", "kya"), ("kya<left>i", "kiixya"),
        ("kya<left><esc>kya<left><del>", "ki"), ("aja<left><bs>", "axya"),
    ])
    func keysThatTheCursorHasPassed(keys: String, typed: String) {
        let t = Typist()
        t.type(keys + "<f10>")
        #expect(t.marked == typed)
    }

    @Test func theCursorInTheMiddleOfAKana() {
        let t = Typist()
        t.type("kkya<left>")
        #expect(t.marked == "っきゃ" && t.reply.marked.cursor == 2)
        t.type("<left>")
        #expect(t.reply.marked.cursor == 1)
        t.type("<left><left>")
        #expect(t.reply.marked.cursor == 0)
        t.type("<right><right><right><right>")
        #expect(t.reply.marked.cursor == 3)
    }

    /// No more can be converted at once, but what is typed in the middle has to stay there.
    @Test func typingInTheMiddleOfAFullComposition() {
        let t = Typist()
        t.type(String(repeating: "a", count: 240) + "<left><left>kya")
        #expect(t.committed == String(repeating: "あ", count: 238))
        #expect(t.marked == "きゃああ" && t.reply.marked.cursor == 2)
        t.type("<enter>")
        #expect(t.committed == String(repeating: "あ", count: 238) + "きゃああ")
        let records = Record.read(t.rows)
        #expect(records.map(\.flags) == [2, 3])
        #expect(records.flatMap(\.segments).map(\.text).joined() == t.committed)

        // At the start there is nothing to commit, but what is typed stays there too.
        let start = Typist()
        start.type(String(repeating: "a", count: 240) + "<home>kya")
        #expect(start.committed.isEmpty && start.marked == "きゃ" + String(repeating: "あ", count: 240))
        start.type("k")
        #expect(start.committed == "きゃ" && start.marked == "ｋ" + String(repeating: "あ", count: 240))
        start.type("i<enter>")
        #expect(start.committed == "きゃき" + String(repeating: "あ", count: 240))
    }

    /// Wherever the cursor is in a text that is as long as it can be, no key is lost.
    @Test(arguments: [1, 2, 3] as [UInt64])
    func nothingTypedIntoAFullCompositionIsLost(seed: UInt64) {
        var random = Seeded(state: seed)
        for findsEnglish in [true, false] {
            var settings = Settings()
            settings.findsEnglish = findsEnglish
            let t = Typist(settings)
            t.type(String(repeating: "ka", count: 236))
            var typed = 236
            for _ in 0..<60 {
                switch Int.random(in: 0..<8, using: &random) {
                case 0: t.type("<home>")
                case 1: t.type("<end>")
                case 2...4: for _ in 0..<Int.random(in: 1..<30, using: &random) { t.type(Bool.random(using: &random) ? "<left>" : "<right>") }
                default:
                    for _ in 0..<Int.random(in: 1..<8, using: &random) {
                        t.type("ka")
                        typed += 1
                    }
                }
            }
            t.type("<enter>")
            #expect(t.committed == String(repeating: "か", count: typed))
        }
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

    /// At the start there is nothing to commit that could make room. What is there stays kana, and can be
    /// converted.
    @Test(arguments: [true, false], ["a", "ka", "kkkya", "xtsu", "nn"])
    func aLongReadingThatIsTypedFromTheStart(findsEnglish: Bool, keys: String) {
        var settings = Settings()
        (settings.findsEnglish, settings.suggests) = (findsEnglish, false)
        for (rest, text) in [(String(repeating: "xtsu", count: 147) + "ka", String(repeating: "っ", count: 147) + "か"), ("", "")] {
            let t = Typist(settings)
            t.type(rest)
            for _ in 0..<320 { t.type("<home>" + keys) }
            let all = t.marked
            #expect(t.committed.isEmpty && all.hasSuffix(text) && all.count > text.count, "\(keys)")
            #expect(all.unicodeScalars.allSatisfy { (0x3041...0x3096).contains($0.value) }, "\(all.prefix(20))")
            #expect(all.count <= DictionaryFile.maxReading)
            // There is an end to it, but only at the start.
            t.type("<home>" + keys)
            #expect(t.marked == all)
            t.type("<space>")
            #expect(!t.segments.isEmpty)
            t.type("<esc><end>" + "ka<enter>")
            #expect(t.committed == all + "か")
        }
    }

    /// Edits can make more keys than can be read. What is shown stays what it is.
    @Test func moreKeysThanCanBeRead() {
        let t = Typist()
        for _ in 0..<230 { t.type("t") }
        t.type("a<left>")
        #expect(t.marked == String(repeating: "っ", count: 229) + "た")
        for key in ["<bs>", "<space>", "<esc>", "<home>", "<del>", "<f7>", "<esc>", "<end>", "<left>"] {
            t.type(key)
            #expect(!t.marked.contains { $0.isASCII }, "\(key)")
        }
        let front = String(repeating: "っ", count: 227)
        #expect(t.committed.isEmpty && t.marked == front + "た" && t.reply.marked.cursor == 227)
        // A key that finds no room makes some.
        t.type("i")
        #expect(t.committed == front && t.marked == "いた")
        t.type("<enter>")
        #expect(t.committed == front + "いた")

        // The same if there is none left only when the key comes.
        let other = Typist()
        for _ in 0..<230 { other.type("t") }
        other.type("a<left>i<enter>")
        #expect(other.committed == String(repeating: "っ", count: 229) + "いた")
    }
}
