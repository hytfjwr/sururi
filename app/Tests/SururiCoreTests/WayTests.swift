import SururiCore
import SururiEngine
import Testing

/// Shift and Enter, which offer other ways to say what has been typed.
@Suite struct WayTests {
    private let typed = "kyouhahayameniagarimasu."
    private let text = "今日は早めに上がります。"
    private let three = [Way("本日は早めに失礼いたします。", .polite), Way("I'll leave early today.", .english), Way("leaveEarly", .name)]

    private func typist(_ change: (inout Settings) -> Void = { _ in }) -> Typist {
        var settings = Settings()
        settings.offersWays = true
        change(&settings)
        return Typist(settings)
    }

    /// Has typed something and asked for other ways, of which some have come.
    private func asked(_ keys: String? = nil, _ ways: [Way]? = nil, isAll: Bool = false) -> Typist {
        let typist = typist()
        ask(typist, keys, ways, isAll: isAll)
        return typist
    }

    private func ask(_ typist: Typist, _ keys: String? = nil, _ ways: [Way]? = nil, isAll: Bool = false) {
        typist.type((keys ?? typed) + "<S-enter>")
        guard let question = typist.reply.question else { Issue.record("nothing is wanted"); return }
        typist.take(typist.session.take(ways ?? three, for: question, isAll: isAll))
    }

    @Test(arguments: ["", "<space>", "<space><space>", "<tab>"]) func itIsEnterUnlessItHasBeenSwitchedOn(_ keys: String) {
        let plain = Typist(), shifted = Typist()
        for typed in [typed, "hello", "Blood", "sinnyuusyainn"] {
            plain.type(typed + keys + "<enter>")
            shifted.type(typed + keys + "<S-enter>")
            #expect(shifted.reply.question == nil && shifted.ways == nil)
        }
        #expect(shifted.committed == plain.committed && shifted.rows == plain.rows && !plain.rows.isEmpty)
    }

    @Test func theyAreAskedForAndOneIsCommitted() {
        let typist = typist()
        typist.type(typed + "<S-enter>")
        #expect(typist.reply.question == text && typist.ways == Ways(text) && typist.session.isAsking)
        #expect(typist.marked == text && typist.focused == 0 && typist.committed.isEmpty)
        // They come one after the other, and the selected one stays where it is.
        typist.take(typist.session.take([three[0]], for: text))
        #expect(typist.ways?.all == [three[0]] && typist.selected == 0 && typist.ways?.isComplete == false)
        typist.take(typist.session.take(Array(three[...1]), for: text))
        typist.type("<space>")
        typist.take(typist.session.take(three, for: text, isAll: true))
        #expect(typist.ways?.all == three && typist.selected == 1 && typist.ways?.isComplete == true)
        #expect(typist.marked == text && typist.reply.question == nil && typist.committed.isEmpty)
        typist.type("<enter>")
        #expect(typist.committed == "I'll leave early today." && typist.marked.isEmpty && typist.isHidden && !typist.session.isAsking)
    }

    @Test func theKeysThatChoose() {
        let typist = asked()
        for (key, index) in [
            ("<space>", 1), ("<tab>", 2), ("<down>", 0), ("<up>", 2), ("<S-tab>", 1), ("<S-space>", 0), ("<C-n>", 1), ("<C-p>", 0),
            ("3", 2), ("1", 0), ("2", 1), ("9", 1), ("4", 1), ("<left>", 1), ("<right>", 1), ("<f6>", 1), ("<pgdn>", 1), ("<kana>", 1), ("<other>", 1),
        ] {
            typist.type(key)
            #expect(typist.selected == index && typist.committed.isEmpty && typist.marked == text, "\(key)")
        }
        typist.type("<enter>")
        #expect(typist.committed == three[1].text)
    }

    @Test func enterTakesTheFirstOneIfNobodyHasChosen() {
        let typist = asked()
        typist.type("<enter>")
        #expect(typist.committed == three[0].text)
        // Whoever still holds shift means the same.
        let shifted = asked()
        shifted.type("<S-enter>")
        #expect(shifted.committed == three[0].text && shifted.reply.question == nil)
    }

    /// Where there is a choice, nothing is committed that nobody has seen.
    @Test func nothingHappensBeforeTheFirstOneIsThere() {
        let typist = typist()
        typist.type(typed + "<S-enter>")
        for key in ["<enter>", "<S-enter>", "<space>", "<tab>", "<down>", "<up>", "<left>"] {
            typist.type(key)
            #expect(typist.committed.isEmpty && typist.ways == Ways(text) && typist.marked == text && typist.reply.question == nil, "\(key)")
        }
        typist.take(typist.session.take(three, for: text))
        typist.type("<enter>")
        #expect(typist.committed == three[0].text)
    }

    @Test(arguments: ["<esc>", "<bs>", "<del>", "<C-g>", "<C-h>"]) func theWayBack(_ key: String) {
        // From what has been typed it is the conversion of it.
        let typed = asked()
        typed.type("<space>" + key)
        #expect(typed.ways == nil && typed.marked == text && typed.committed.isEmpty && typed.segments.count > 1)
        typed.type("<enter>")
        #expect(typed.committed == text && !typed.rows.isEmpty)
        // And otherwise what was chosen there.
        for keys in ["kikaiwo<space><space>", "kaigi<tab><tab>"] {
            let plain = typist(), typist = typist()
            plain.type(keys)
            ask(typist, keys)
            typist.type(key)
            #expect(typist.marked == plain.marked && typist.selected == plain.selected && typist.choices == plain.choices, "\(keys)")
            typist.type("<enter>")
            plain.type("<enter>")
            #expect(typist.committed == plain.committed && typist.rows == plain.rows)
        }
    }

    /// Typing on right after the key must not depend on whether one has come by then.
    @Test(arguments: [0, 1, 3]) func typingOnKeepsTheTextUntilOneIsChosen(_ count: Int) {
        let typist = asked(nil, Array(three.prefix(count)))
        typist.type("ka")
        #expect(typist.committed == text && typist.marked == "か" && !typist.rows.isEmpty)
    }

    @Test func typingOnTakesTheOneThatWasChosen() {
        for keys in ["<space>", "2", "<space><space><up>"] {
            let typist = asked()
            typist.type(keys + "ka")
            #expect(typist.committed == three[1].text && typist.marked == "か")
        }
        // Going back to the first one is a choice too.
        let typist = asked()
        typist.type("<space><up>ka")
        #expect(typist.committed == three[0].text && typist.marked == "か")
    }

    @Test func aDigitIsTextUntilThereIsARowForIt() {
        let typist = asked(nil, [])
        typist.type("3")
        #expect(typist.committed == text && typist.marked == "3")
    }

    /// The cursor goes elsewhere. Some apps write what they show by themselves then.
    @Test func theFieldKeepsWhatItShows() {
        for keys in ["", "<space>", "3"] {
            let typist = asked()
            typist.type(keys)
            let shown = typist.marked
            typist.take(typist.session.commit())
            #expect(shown == text && typist.committed == text && !typist.rows.isEmpty && typist.isHidden)
        }
    }

    @Test func aClickTakesOne() {
        let typist = asked()
        typist.take(typist.session.pick(3))
        typist.take(typist.session.pick(-1))
        #expect(typist.committed.isEmpty && typist.ways?.all == three)
        typist.take(typist.session.pick(2))
        #expect(typist.committed == "leaveEarly" && typist.isHidden)
    }

    @Test func otherKeysThatEndIt() {
        for (keys, committed) in [("", text), ("<space>", three[1].text)] {
            let eisu = asked()
            eisu.type(keys + "<eisu>")
            #expect(eisu.committed == committed && eisu.session.mode == .roman && eisu.reply.mode == .roman)
            let foreign = asked()
            foreign.type(keys)
            foreign.press(KeyPress(.foreign))
            #expect(foreign.committed == committed && !foreign.reply.handled)
            let switched = asked()
            switched.type(keys)
            switched.take(switched.session.select(.roman))
            #expect(switched.committed == committed)
        }
        let typist = asked()
        typist.take(typist.session.cancel())
        #expect(typist.committed.isEmpty && typist.marked.isEmpty && !typist.session.isAsking)
    }

    @Test func whatNobodyWaitsForDoesNothing() {
        let typist = typist()
        typist.type(typed + "<S-enter>")
        typist.take(typist.session.take(three, for: "いいえ。"))
        #expect(typist.ways == Ways(text) && typist.marked == text)
        typist.type("<esc>")
        typist.take(typist.session.take(three, for: text, isAll: true))
        #expect(typist.ways == nil && typist.marked == text && typist.committed.isEmpty)
    }

    /// The window says so, and the next key is for what there was before.
    @Test func whenNothingHasBeenFound() {
        let typist = asked(nil, [], isAll: true)
        #expect(typist.ways?.isInVain == true && typist.marked == text && typist.committed.isEmpty)
        typist.type("<enter>")
        #expect(typist.committed == text && !typist.rows.isEmpty)

        let back = asked(nil, [], isAll: true)
        back.type("<esc>")
        #expect(back.ways == nil && back.marked == text)

        let plain = self.typist(), next = self.typist()
        plain.type("kikaiwo<space><space>")
        ask(next, "kikaiwo<space>", [], isAll: true)
        next.type("<space>")
        #expect(next.choices == plain.choices && next.selected == plain.selected && next.marked == plain.marked && !next.choices.isEmpty)

        let on = asked(nil, [], isAll: true)
        on.type("ka")
        #expect(on.committed == text && on.marked == "か")

        let again = asked(nil, [], isAll: true)
        again.type("<S-enter>")
        #expect(again.reply.question == text && again.ways == Ways(text))
    }

    @Test func nothingIsAskedInAPasswordField() {
        let plain = typist(), typist = typist()
        for some in [typist, plain] { some.session.isPrivate = true }
        typist.type(typed + "<S-enter>")
        plain.type(typed + "<enter>")
        #expect(typist.reply.question == nil && typist.ways == nil && typist.committed == plain.committed && !typist.committed.isEmpty)
        // It becomes one while they are on show.
        let late = asked()
        late.type("<space>")
        late.session.isPrivate = true
        late.type("<left>")
        #expect(late.ways == nil && late.marked == text && !late.session.isAsking)
        late.type("<enter>")
        #expect(late.committed == text)
    }

    /// There is nothing to say in another way.
    @Test(arguments: ["hello", "Blood", "hello!", "README.md", "iPhone15", "123", "...", "rust<space>"]) func whatHasNoJapaneseIsCommitted(_ keys: String) {
        let plain = typist(), typist = typist()
        plain.type(keys + "<enter>")
        typist.type(keys + "<S-enter>")
        #expect(typist.reply.question == nil && typist.ways == nil && !typist.committed.isEmpty)
        #expect(typist.committed == plain.committed && typist.rows == plain.rows && typist.marked.isEmpty)
    }

    /// Somebody has registered how it is to be written, and that may be an address with many lines.
    @Test(arguments: ["asanogoaisatu<tab>", "asanogoaisatu<space>"]) func aRegisteredTextIsCommitted(_ keys: String) throws {
        let greeting = UserWord(reading: "あさのごあいさつ", text: "いつもお世話になっております。\n架空商事の山田です。", kind: .text, time: 1)
        let typist = typist()
        typist.session.past.user = try UserTable([greeting])
        typist.type(keys + "<S-enter>")
        #expect(typist.reply.question == nil && typist.rows.isEmpty)
        #expect(typist.committed == greeting.text)
    }

    @Test func whatIsTypedBehindAWay() {
        let sentence = [Way("See you.", .english)]
        // A sentence in English stands apart from the one in front of it.
        let typist = asked()
        typist.type("2<enter>")
        ask(typist, "mata.", sentence)
        typist.type("<enter>")
        #expect(typist.committed == "I'll leave early today. See you.")
        // But not twice, if somebody has typed the space.
        let spaced = asked()
        spaced.type("2<enter><space>")
        #expect(!spaced.reply.handled)
        ask(spaced, "mata.", sentence)
        spaced.type("<enter>")
        #expect(spaced.written == ["I'll leave early today.", " ", "See you."])
        // And not on a line of its own, behind Japanese, or if it is a name.
        for (first, next, all) in [
            ("2<enter><enter>", sentence, "I'll leave early today.See you."), ("1<enter>", sentence, "本日は早めに失礼いたします。See you."),
            ("2<enter>", [Way("seeYou", .name)], "I'll leave early today.seeYou"), ("2<enter>", [Way("それでは、また。", .polite)], "I'll leave early today.それでは、また。"),
        ] {
            let other = asked()
            other.type(first)
            ask(other, "mata.", next)
            other.type("<enter>")
            #expect(other.committed == all)
        }
        // A word that has been typed is English too.
        let word = self.typist()
        word.type("Blood<enter>")
        ask(word, "mata.", sentence)
        word.type("<enter>")
        #expect(word.committed == "Blood See you.")
    }

    /// Behind English it is the narrow one that the app writes, and behind Japanese the wide one.
    @Test(arguments: [("2", false), ("1", true)]) func aSpaceBehindAWay(_ key: String, _ isWide: Bool) {
        let typist = asked()
        typist.type(key + "<enter><space>")
        #expect(typist.reply.handled == isWide && typist.reply.commit == (isWide ? "\u{3000}" : ""))
    }

    /// The text goes on behind an English word, and keeps the space in front of it.
    @Test func theSpaceInFrontStays() {
        let typist = typist()
        typist.type("rust<space>iphonewokau")
        #expect(typist.marked.hasPrefix(" "))
        typist.type("<S-enter>")
        let question = typist.reply.question
        #expect(question?.hasPrefix(" ") == false && typist.marked == " " + (question ?? ""))
        let other = typist
        other.take(other.session.take([Way("I'll buy an iPhone.", .english)], for: question ?? ""))
        other.type("<enter>")
        #expect(other.committed.hasSuffix(" I'll buy an iPhone.") && !other.committed.contains("  "))
    }

    /// Nobody has typed it, and the sentence in front of it does not go on behind it.
    @Test func aWayIsNotInTheHistory() throws {
        let typist = typist()
        typist.type("siryouwo<space><enter>")
        let rows = typist.rows
        #expect(!rows.isEmpty)
        ask(typist)
        typist.type("<enter>")
        #expect(typist.rows == rows)
        typist.type("okurimasu<space><enter>")
        #expect(try typist.sentences() == ["資料を", "送ります"])
    }

    /// A long number is not remembered, even if its beginning has come with a way.
    @Test func digitsGoOnBehindAWay() {
        let typist = asked(nil, [Way("The number is 411111111", .english)])
        typist.type("<enter>1111111<enter>")
        #expect(typist.committed == "The number is 4111111111111111" && typist.rows.isEmpty)
    }

    /// Any keys in any order, and the ways come at any moment. None is committed unless it was on show and somebody has
    /// taken it, and nothing else gets lost.
    @Test(arguments: seeds(from: 21)) func anyKeys(seed: UInt64) throws {
        var random = Seeded(state: seed)
        let letters = Array("aiueoaiueokstnhmyrwg,.15Az".utf8)
        let keys: [KeyPress.Key] = [
            .space, .space, .enter, .enter, .tab, .backspace, .escape, .left, .up, .down, .home, .pageDown, .function(7), .eisu, .kana, .other,
        ]
        let t = typist()
        let some = ["丁寧な言い方です。", "In other words.", "otherWords"].map { Way("〔\($0)〕", $0.first == "丁" ? .polite : .english) }
        var isChosen = false, taken = 0
        for i in 0..<4000 {
            let before = t.ways
            let chance = Int.random(in: 0..<100, using: &random)
            var key = KeyPress(chance < (before == nil ? 78 : 15) ? .character(letters.randomElement(using: &random)!) : keys.randomElement(using: &random)!)
            key.shift = Int.random(in: 0..<100, using: &random) < 8
            if before == nil, chance > 86 { key = KeyPress(.enter, shift: true) }
            let reply = t.press(key)
            if t.session.mode == .roman { t.press(KeyPress(.kana)) }
            let count = before?.all.count ?? 0
            if count > 0 {
                switch key.key {
                case .space, .tab, .up, .down: isChosen = true
                case .character(let c) where c > 0x30 && Int(c) <= 0x30 + count: isChosen = true
                default: break
                }
            }
            if reply.commit.contains("〔") {
                let was = try #require(before, "seed \(seed), key \(i)")
                #expect(reply.commit.hasSuffix(was.all[was.selected].text) && (isChosen || key.key == .enter), "seed \(seed), key \(i)")
                #expect(reply.rows.isEmpty)
                taken += 1
            } else if before != nil, t.ways == nil, !reply.commit.isEmpty {
                #expect(reply.commit.hasSuffix(before!.text) && !isChosen, "seed \(seed), key \(i): \(reply.commit)")
            }
            if t.ways == nil { isChosen = false }
            #expect(t.session.isAsking == (t.ways != nil) && (t.ways == nil || t.marked.hasSuffix(t.ways!.text)))
            if let ways = t.ways, Int.random(in: 0..<100, using: &random) < 50 {
                let more = min(ways.all.count + Int.random(in: 0...2, using: &random), some.count)
                t.take(t.session.take(Array(some.prefix(more)), for: ways.text, isAll: Bool.random(using: &random)))
            }
        }
        #expect(taken > 20, "seed \(seed): \(taken)")
        #expect(try t.sentences().allSatisfy { !$0.contains("〔") })
    }
}
