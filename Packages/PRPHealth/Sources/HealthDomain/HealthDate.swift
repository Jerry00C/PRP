import Foundation

/// Local calendar dates are `YYYY-MM-DD` strings. All arithmetic is done in a fixed Gregorian/UTC
/// calendar so it never depends on the device time zone or DST.
public enum HealthDate {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }()

    public static func isValid(_ s: String) -> Bool {
        guard s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
              let d = date(s) else { return false }
        return string(d) == s
    }

    static func date(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }

    static func string(_ d: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public static func adding(_ days: Int, to s: String) -> String {
        guard let d = date(s), let r = calendar.date(byAdding: .day, value: days, to: d) else { return s }
        return string(r)
    }

    /// 1 = Monday … 7 = Sunday.
    public static func weekday(_ s: String) -> Int {
        guard let d = date(s) else { return 1 }
        let w = calendar.component(.weekday, from: d)   // 1 = Sunday
        return w == 1 ? 7 : w - 1
    }

    /// Monday of the week containing `s` (weeks run Monday–Sunday).
    public static func monday(of s: String) -> String { adding(1 - weekday(s), to: s) }

    /// The Monday after the week containing `s` (on a Monday this is 7 days later).
    public static func nextMonday(after s: String) -> String { adding(7, to: monday(of: s)) }

    /// Today in the device's current time zone.
    public static func today(_ now: Date = Date(), timeZone: TimeZone = .current) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = timeZone
        let p = c.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }
}

/// Inclusive date range; nil bound = open.
public struct DateRange: Equatable, Sendable {
    public var from: String?
    public var to: String?
    public init(from: String?, to: String?) { self.from = from; self.to = to }

    public static let all = DateRange(from: nil, to: nil)

    public func contains(_ d: String) -> Bool { (from.map { d >= $0 } ?? true) && (to.map { d <= $0 } ?? true) }
}

/// Date range choices on the import page. Dates before today are never imported, whatever the range.
public enum ImportRangePreset: String, CaseIterable, Sendable {
    case nextWeek, next7, next14, next30, all

    public static let `default`: ImportRangePreset = .nextWeek

    public var title: String {
        switch self {
        case .nextWeek: "下周（周一–周日）"
        case .next7: "接下来 7 天"
        case .next14: "接下来 14 天"
        case .next30: "接下来 30 天"
        case .all: "全部日期"
        }
    }

    public func range(today: String) -> DateRange {
        switch self {
        case .nextWeek:
            let mon = HealthDate.nextMonday(after: today)
            return DateRange(from: mon, to: HealthDate.adding(6, to: mon))
        case .next7: return DateRange(from: today, to: HealthDate.adding(6, to: today))
        case .next14: return DateRange(from: today, to: HealthDate.adding(13, to: today))
        case .next30: return DateRange(from: today, to: HealthDate.adding(29, to: today))
        case .all: return .all
        }
    }
}
