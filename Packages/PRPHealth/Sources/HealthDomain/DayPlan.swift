import Foundation
import HealthModel

// 整天的饮食计划 (docs/mocks/PRP_UI_Mock_v3_Edit.html §3, 2026-11-28): edit every meal of a day at once, clear a day,
// delete one meal. Logged meals are read only here (Undo them on the Diet page first).

/// The 「编辑整天」 page as typed: one section per meal session; quantities are text (empty = 适量).
public struct DayPlanDraft: Equatable, Sendable, Codable {
    public struct Row: Equatable, Sendable, Codable {
        public var ingredientId: String
        public var text: String
        public init(ingredientId: String, text: String) { self.ingredientId = ingredientId; self.text = text }
    }

    public struct Section: Equatable, Sendable, Identifiable, Codable {
        public var id: String                 // the meal id `date:session`
        public var session: MealSession
        public var name: String
        public var logged: Bool               // read only
        public var skipped: Bool              // 「不吃」 (kept as it is)
        public var rows: [Row]
    }

    public var date: String
    public var sections: [Section]
}

public struct DayPlanSummary: Equatable, Sendable, Codable {
    public var kcal: String                   // 「2,610」, 「—」 while a quantity is not a number
    public var target: String                 // 「/ 2,650 kcal」, empty without a target
    public var pcf: String                    // 「P 196 / 200 · C 280 / 283 · F 78 / 80」
}

