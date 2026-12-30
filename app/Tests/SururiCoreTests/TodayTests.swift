import Foundation
import SururiCore
import Testing

/// Dates and times among the candidates of 今日, 明日 and 今.
@Suite struct TodayTests {
    /// Someone in Japan at an hour of their own calendar.
    private func typist(_ time: String, _ settings: Settings = Settings()) -> Typist {
        let t = Typist(settings)
        t.session.calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        t.clock.time = Self.time(time)
        return t
    }

    private static func time(_ text: String) -> UInt32 {
        let parse = DateFormatter()
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.timeZone = TimeZone(identifier: "Asia/Tokyo")
        parse.dateFormat = "yyyy-MM-dd HH:mm"
        return UInt32(parse.date(from: text)!.timeIntervalSince1970)
    }

    /// The candidates of the first phrase.
    private func choices(_ keys: String, at time: String, _ settings: Settings = Settings()) -> [String] {
        let t = typist(time, settings)
        t.type(keys + "<space><space>")
        return t.choices.map(\.text)
    }

    @Test(arguments: [
        ("kyou", "2026/12/29", "12月29日（火）"), ("honjitu", "2026/12/29", "12月29日（火）"),
        ("hiduke", "2026/12/29", "12月29日（火）"), ("asita", "2026/12/30", "12月30日（水）"),
        ("asu", "2026/12/30", "12月30日（水）"), ("asatte", "2026/12/31", "12月31日（木）"),
        ("siasatte", "2027/1/1", "1月1日（金）"), ("kinou", "2026/12/28", "12月28日（月）"),
        ("ototoi", "2026/12/27", "12月27日（日）"), ("ima", "9:05", "9時5分"), ("jikoku", "9:05", "9時5分"),
    ])
    func wordsForADayOrAnHour(_ keys: String, _ short: String, _ long: String) {
        let list = choices(keys, at: "2026-12-29 09:05")
        #expect(Array(list[2...3]) == [short, long], "\(keys): \(list.prefix(9))")
    }

    @Test func theFirstTwoStay() {
        #expect(choices("kyou", at: "2026-12-29 09:05").first == "今日")
        let words = choices("kinou", at: "2026-12-29 09:05").prefix(2)
        #expect(Set(words) == ["昨日", "機能"])
    }

    @Test func particlesStay() {
        let t = typist("2026-12-29 09:05")
        t.type("kyouhaharerasii<space><space><down>")
        #expect(t.segments == ["2026/12/29は", "晴れらしい"])
        #expect(choices("imakara", at: "2026-12-29 23:40").contains("23時40分から"))
    }

    @Test(arguments: ["kyouto", "kyouju", "imaiti", "asuka", "kyoudai", "asagohan"])
    func otherWordsHaveNone(_ keys: String) {
        let list = choices(keys, at: "2026-12-29 09:05")
        #expect(!list.contains { $0.contains { $0.isNumber && $0.isASCII } }, "\(keys): \(list.prefix(9))")
    }

    @Test(arguments: [
        ("2026-12-31 23:59", "asita", "2027/1/1"), ("2027-01-01 00:00", "kinou", "2026/12/31"),
        ("2028-02-28 12:00", "asita", "2028/2/29"), ("2027-02-28 12:00", "asita", "2027/3/1"),
        ("2027-01-01 00:00", "kyou", "2027/1/1"), ("2027-01-01 00:00", "ima", "0:00"),
        ("2027-01-01 12:00", "ima", "12:00"), ("2026-12-29 23:59", "ima", "23:59"),
    ])
    func theEndsOfDaysAndMonths(_ time: String, _ keys: String, _ text: String) {
        #expect(choices(keys, at: time)[2] == text)
    }

    @Test func theDayOfThePlace() {
        let t = typist("2026-12-29 08:00")
        t.session.calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        t.type("kyou<space><space>")
        #expect(t.choices[2].text == "2026/12/28")
        t.type("<esc><esc>")
        t.session.calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        t.type("kyou<space><space>")
        #expect(t.choices[2].text == "2026/12/29")
    }

    /// In New York the clocks go forward on 2027-03-14, a day of 23 hours.
    @Test func aDayOfAnotherLength() {
        let t = Typist()
        t.session.calendar.timeZone = TimeZone(identifier: "America/New_York")!
        t.clock.time = 1_804_998_600  // 23:30 on the 13th
        t.type("asita<space><space>")
        #expect(t.choices[2].text == "2027/3/14")
        t.type("<esc><esc>asatte<space><space>")
        #expect(t.choices[2].text == "2027/3/15")
    }

    /// They look like what is typed by hand.
    @Test(arguments: [WidthRule.Width.half, .full], [WidthRule.Width.half, .full])
    func theWidthsOfTheSettings(_ digits: WidthRule.Width, _ symbols: WidthRule.Width) {
        var settings = Settings()
        settings.width = WidthRule(digits: digits, symbols: symbols)
        let list = choices("kyou", at: "2026-12-29 09:05", settings)
        #expect(list[2] == shown("2026/12/29", settings))
        let day = shown("12", settings) + "月" + shown("29", settings) + "日"
        #expect(list[3] == day + (symbols == .full ? "（火）" : "(火)"))
    }

    /// What was chosen for きょう on one day is wrong on the next.
    @Test func aDateDoesNotComeBackForTheWord() throws {
        let t = typist("2026-12-29 09:05")
        for _ in 0..<3 { t.type("kyou<space><space><down><down><enter>") }
        #expect(t.committed == "12月29日（火）12月29日（火）12月29日（火）")
        #expect(try t.sentences().joined() == t.committed)
        t.session.past = Past(main: .empty, recent: try HistoryIndex.empty.adding(t.rows))
        t.clock.time = Self.time("2026-12-30 09:05")
        t.type("kyou")
        #expect(!t.choices.contains { $0.text.contains("29日") })
        t.type("<space><space>")
        #expect(t.choices.first?.text == "今日")
        #expect(!t.choices.contains { $0.text.contains("29日") })
        #expect(t.choices[3].text == "12月30日（水）")
        // Whoever begins to type the date itself gets it.
        t.type("<esc><esc>12")
        #expect(t.choices.contains { $0.text == "12月29日（火）" }, "\(t.choices.map(\.text))")
    }
}
