import Foundation
import HealthModel

// Mine → 训练 / 饮食历史 (Spec: last 6 weeks; presets 7 days / 2 / 4 / 6 weeks / custom).

public enum HistoryPreset: String, CaseIterable, Sendable {
    case last7, last14, last28, last42
    public var title: String {
        switch self { case .last7: "近 7 天"; case .last14: "近 2 周"; case .last28: "近 4 周"; case .last42: "近 6 周" }
    }
    var days: Int { switch self { case .last7: 7; case .last14: 14; case .last28: 28; case .last42: 42 } }
}

public struct HistoryRange: Equatable, Sendable {
    public let today: String
    public private(set) var preset: HistoryPreset?          // nil = 自定义
    public private(set) var from: String
    public private(set) var to: String

    /// The earliest day that can be looked at: today − 6 weeks (41 days back).
    public var earliest: String { HealthDate.adding(-41, to: today) }

    public init(today: String) {
        self.today = today; preset = .last42; from = HealthDate.adding(-41, to: today); to = today
    }

    public mutating func set(_ p: HistoryPreset) {
        preset = p; from = HealthDate.adding(-(p.days - 1), to: today); to = today
    }

    public mutating func setCustom() { preset = nil }

    func clamp(_ d: String) -> String { max(earliest, min(today, d)) }

    public mutating func setFrom(_ d: String) {
        preset = nil; from = clamp(d); if from > to { to = from }
    }

    public mutating func setTo(_ d: String) {
        preset = nil; to = clamp(d); if from > to { from = to }
    }

    public func contains(_ d: String) -> Bool { d >= from && d <= to }

    public var days: Int {
        var n = 1, d = from
        while d < to { d = HealthDate.adding(1, to: d); n += 1 }
        return n
    }

    /// 「10/19 — 11/29 · 42 天 · 最早可查 10/19」
    public var note: String {
        "\(HealthDate.short(from)) — \(HealthDate.short(to)) · \(days) 天 · 最早可查 \(HealthDate.short(earliest))"
    }
}

public struct HistoryTag: Equatable, Sendable, Codable {
    public enum Status: String, Equatable, Sendable, Codable { case done, skipped, planned }
    public var text: String
    public var status: Status
    public init(text: String, status: Status) { self.text = text; self.status = status }
}

public struct HistoryRow: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var type: CategoryType
    public var title: String
    public var time: String
    public var tags: [HistoryTag]
    public var runLines: [String]
    public var minutes: String
}

public struct HistoryGroup: Equatable, Sendable, Codable {
    public var date: String
    public var count: String
    public var rows: [HistoryRow]
}

public struct TrainingHistory: Equatable, Sendable, Codable {
    public var count: Int
    public var minutes: Int
    public var weeklyAverage: String
    public var groups: [HistoryGroup]
}

public struct DetailLine: Equatable, Sendable, Codable {
    public var left: String
    public var right: String
    public init(left: String, right: String) { self.left = left; self.right = right }
}

public struct DetailSection: Equatable, Sendable, Codable {
    public var title: String
    public var subtitle: String?
    public var rows: [DetailLine]
}

public struct SessionDetail: Equatable, Sendable, Codable {
    public var title: String
    public var badge: String
    public var subtitle: String
    public var sections: [DetailSection]
}

public struct MealHistoryRow: Equatable, Sendable, Identifiable, Codable {
    public var id: String { date }
    public var date: String
    public var title: String
    public var detail: String
    public var kcal: String
    public var share: String
}

public struct MealHistory: Equatable, Sendable, Codable {
    public var averageKcal: String
    public var averageProtein: String
    public var loggedDays: String
    public var rows: [MealHistoryRow]
}

public struct MealDayEntry: Equatable, Sendable, Codable {
    public var title: String
    public var items: String
    public var kcal: String
}

public struct MealDayDetail: Equatable, Sendable, Codable {
    public var title: String
    public var badge: String
    public var protein: String
    public var carb: String
    public var fat: String
    public var meals: [MealDayEntry]
}

