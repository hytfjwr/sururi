import Foundation

/// The date or the time that a word such as 今日 or 今 stands for, in figures.
enum Today {
    /// How many days it is from today.
    private static let days = [
        "きょう": 0, "ほんじつ": 0, "ひづけ": 0, "あした": 1, "あす": 1, "みょうにち": 1, "あさって": 2, "しあさって": 3,
        "きのう": -1, "さくじつ": -1, "おととい": -2, "いっさくじつ": -2,
    ]
    private static let now: Set = ["いま", "じこく"]
    private static let weekdays = [
        ("にち", "日"), ("げつ", "月"), ("か", "火"), ("すい", "水"), ("もく", "木"), ("きん", "金"), ("ど", "土"),
    ]

    /// The ways to write it, or none if the word is not one of these. The readings are those of the
    /// figures: what is kept under きょう would come back on another day.
    static func written(_ word: String, now time: UInt32, in calendar: Calendar) -> [(reading: String, text: String)] {
        let date = Date(timeIntervalSince1970: TimeInterval(time))
        if now.contains(word) {
            let at = calendar.dateComponents([.hour, .minute], from: date)
            guard let hour = at.hour, let minute = at.minute else { return [] }
            let short = "\(hour):\(minute < 10 ? "0" : "")\(minute)"
            let unit = minute == 0 || [2, 5, 7, 9].contains(minute % 10) ? "ふん" : "ぷん"
            return [(short, short), ("\(hour)じ\(minute)\(unit)", "\(hour)時\(minute)分")]
        }
        guard let distance = days[word], let day = calendar.date(byAdding: .day, value: distance, to: date) else { return [] }
        let at = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
        guard let year = at.year, let month = at.month, let day = at.day, let weekday = at.weekday else { return [] }
        let short = "\(year)/\(month)/\(day)"
        let name = weekdays[weekday - 1]
        return [(short, short), ("\(month)がつ\(day)にち(\(name.0))", "\(month)月\(day)日(\(name.1))")]
    }
}
