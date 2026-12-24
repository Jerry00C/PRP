import Foundation
import HealthModel

// 一周热量 (docs/mocks/PRP_UI_Mock_v7_Plans.html §7, 2026-12-06): Mine → 目标 shows a week as one table (kcal, P, C, F per
// day), saved once; a week can be saved by name and added to another week (its 7 days replaced; the total stays).

public struct MacroWeekRow: Equatable, Sendable, Identifiable, Codable {
    public var id: String { date }
    public var date: String
    public var label: String           // 「一 7」
    public var values: [String]        // kcal, P, C, F as typed
    public var own: Bool               // had its own target when loaded
}

public struct MacroWeekDraft: Equatable, Sendable, Codable {
    public var monday: String
    public var rows: [MacroWeekRow]
}

public struct MacroWeekCard: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var average: String         // 「平均 2,029 kcal」
    public var bars: [Double]          // 7 heights, 0…1
    public var saved: String
}

