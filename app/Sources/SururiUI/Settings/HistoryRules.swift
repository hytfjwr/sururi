import Foundation
import SururiStore

/// One value that a pop-up offers.
struct LimitChoice: Equatable {
    var title: String
    var value: Int
}

/// What the history tab says and decides, apart from its views.
enum HistoryRules {
    private static let counts: [LimitChoice] = [
        .init(title: "無制限", value: 0), .init(title: "1 万件", value: 10_000), .init(title: "10 万件", value: 100_000),
        .init(title: "50 万件", value: 500_000), .init(title: "100 万件", value: 1_000_000),
    ]

    private static let days: [LimitChoice] = [
        .init(title: "無期限", value: 0), .init(title: "1 か月", value: 30), .init(title: "3 か月", value: 90),
        .init(title: "6 か月", value: 180), .init(title: "1 年", value: 365), .init(title: "3 年", value: 1095),
    ]

    /// The limits to choose from. A stored value that is not among them is one more.
    static func countChoices(_ stored: Int) -> [LimitChoice] {
        counts.contains { $0.value == stored } ? counts : counts + [.init(title: "\(grouped(stored)) 件", value: stored)]
    }

    static func dayChoices(_ stored: Int) -> [LimitChoice] {
        days.contains { $0.value == stored } ? days : days + [.init(title: "\(grouped(stored)) 日", value: stored)]
    }

    private static func grouped(_ number: Int) -> String {
        number.formatted(.number.locale(Locale(identifier: "ja_JP")))
    }

    /// How much is stored: the number, and what follows it.
    static func amount(count: Int, size: Int) -> (number: String, rest: String) {
        (grouped(count), "件、" + (size < 50_000 ? "0.1 MB 未満" : String(format: "%.1f MB", Double(size) / 1e6)))
    }

    struct Trouble: Equatable {
        var title: String
        var detail: String
    }

    /// Why the history cannot be read or written, or nil.
    static func trouble(_ state: HistoryStore.State) -> Trouble? {
        switch state {
        case .unreadable:
            Trouble(
                title: "履歴を読めません",
                detail: "鍵かファイルが足りません。いま確定した文も保存できません。ファイルはそのまま残してあります。「すべて…」で消すと、新しく記録を始められます。")
        case .locked:
            Trouble(
                title: "履歴の鍵を使えません",
                detail: "履歴を読めず、いま確定した文も、まだ保存していません。メニューの「履歴を探す…」を開くと、もう一度試します。別の Mac から移した履歴は読めないので、「すべて…」で消すと、新しく記録を始められます。")
        case .failed:
            Trouble(title: "履歴を読み書きできませんでした", detail: "ディスクの空きを確かめてください。しばらくすると、自動でやり直します。")
        case .taken:
            Trouble(title: "別の「するり」が履歴を使っています", detail: "それが終わると、こちらで確定した文も保存します。")
        case .loading, .ready:
            nil
        }
    }

    /// What is wrong with a part of the history, or nil.
    static func remark(damaged: Int, hasLeftovers: Bool) -> String? {
        if hasLeftovers { return "消した履歴の古いファイルか鍵が、まだ残っています。自動でもう一度消します。" }
        return damaged > 0 ? "読めない部分が \(grouped(damaged)) か所あります。" : nil
    }

    /// Whether keeping at most `limit` records deletes some of `records`. 0 keeps all.
    static func deletes(keeping limit: Int, of records: Int) -> Bool {
        limit > 0 && records > limit
    }

    /// Whether keeping records for `days` deletes the oldest one. 0 keeps all.
    static func deletes(keepingDays days: Int, oldest: UInt32?, now: Date) -> Bool {
        guard days > 0, let oldest else { return false }
        return Int(oldest) < Int(now.timeIntervalSince1970) - days * 86400
    }
}

/// A period of the history to delete.
enum DeletePeriod: Equatable {
    case lastHour, today, lastWeek, lastMonth
    /// Whole days, both included.
    case days(from: Date, through: Date)

    /// Seconds since 1970, both ends included, or nil if the period ends before it starts.
    func seconds(now: Date, calendar: Calendar) -> ClosedRange<UInt32>? {
        func second(_ date: Date) -> Int { Int(date.timeIntervalSince1970.rounded(.down)) }
        func ago(_ unit: Calendar.Component, _ count: Int) -> Date {
            calendar.date(byAdding: unit, value: -count, to: now) ?? now
        }
        let start: Date
        var end = second(now)
        switch self {
        case .lastHour: start = ago(.hour, 1)
        case .today: start = calendar.startOfDay(for: now)
        case .lastWeek: start = ago(.day, 7)
        case .lastMonth: start = ago(.day, 30)
        case .days(let from, let through):
            start = calendar.startOfDay(for: from)
            let last = calendar.startOfDay(for: through)
            guard start <= last, let next = calendar.date(byAdding: .day, value: 1, to: last) else { return nil }
            end = second(calendar.startOfDay(for: next)) - 1
        }
        return UInt32(clamping: second(start))...UInt32(clamping: max(second(start), end))
    }
}
