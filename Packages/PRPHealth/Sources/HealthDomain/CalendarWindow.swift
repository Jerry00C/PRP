import Foundation
import HealthModel

/// Spec「展示日期范围」: forward to today + 14; back to today − 14, or to the earliest record if that is later.
/// Records = non-planned sessions, logged meals, weights. Weeks run Monday–Sunday.
public struct CalendarWindow: Equatable, Sendable, Codable {
    public let today: String
    public let minDate: String
    public let maxDate: String

    public static let forwardDays = 14
    public static let backwardDays = 14



    public func contains(_ d: String) -> Bool { d >= minDate && d <= maxDate }

    public var initialWeek: String { HealthDate.monday(of: today) }

    public func days(weekStart: String) -> [String] { (0..<7).map { HealthDate.adding($0, to: weekStart) } }




}

extension HealthDate {
    /// "11/25".
    public static func short(_ d: String) -> String { String(d.suffix(5)).replacingOccurrences(of: "-", with: "/") }

    public static func weekdayName(_ d: String) -> String {
        ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][weekday(d) - 1]
    }
}
