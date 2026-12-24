import Foundation
import HealthModel

// 餐次设置 (docs/mocks/PRP_UI_Mock_v3_Edit.html §4, 2026-11-28): the six built-in meal types can be renamed, hidden and
// moved, not deleted; custom ones can be added, deleted while unused, hidden once used. Names 1–12 characters, unique.

public struct MealTypeRow: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var hidden: Bool
    public var builtIn: Bool
    public var canDelete: Bool            // custom and never used by a meal
}

