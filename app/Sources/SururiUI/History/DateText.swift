import Foundation

/// When a sentence was written, as the window says it.
struct DateText: Equatable {
    private static let weekdays = ["日", "月", "火", "水", "木", "金", "土"]

    /// The day as a row says it. It is the same for two sentences only if they are from the same day.
    var day: String
    var clock: String
    /// The date itself, and the year if it is another one than now.
    var date: String
    var year: String?

    /// As it is read out.
    var spoken: String { (day.contains("/") ? (year ?? "") + date : day) + " " + clock }

    init(_ time: Date, now: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: time)
        let (year, month, day) = (parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let (then, today) = (calendar.startOfDay(for: time), calendar.startOfDay(for: now))
        let ago = calendar.dateComponents([.day], from: then, to: today).day ?? 0
        let minute = parts.minute ?? 0
        clock = "\(parts.hour ?? 0):\(minute < 10 ? "0" : "")\(minute)"
        date = "\(month)月\(day)日"
        self.year = year == calendar.component(.year, from: now) ? nil : "\(year)年"
        self.day = switch ago {
        case 0 where time <= now: "今日"
        case 1: "昨日"
        case 2..<7: weekdays(parts.weekday)
        // Short, because the time stands beside it.
        default: self.year == nil ? date : "\(year)/\(month)/\(day)"
        }

        func weekdays(_ number: Int?) -> String { Self.weekdays[(number ?? 1) - 1] + "曜" }
    }
}
