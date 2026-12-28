import Foundation

/// When a sentence was written, as a row says it.
enum DateText {
    private static let weekdays = ["日", "月", "火", "水", "木", "金", "土"]

    static func string(_ time: Date, now: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: time)
        let (year, month, day) = (parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let (then, today) = (calendar.startOfDay(for: time), calendar.startOfDay(for: now))
        let ago = calendar.dateComponents([.day], from: then, to: today).day ?? 0
        if time <= now, ago < 7 {
            let minute = parts.minute ?? 0
            let clock = "\(parts.hour ?? 0):\(minute < 10 ? "0" : "")\(minute)"
            switch ago {
            case 0: return "今日 " + clock
            case 1: return "昨日 " + clock
            default: return weekdays[(parts.weekday ?? 1) - 1] + "曜 " + clock
            }
        }
        let date = "\(month)月\(day)日"
        return year == calendar.component(.year, from: now) ? date : "\(year)年" + date
    }
}
