import Foundation
import HealthModel

// Mine → 模板 (docs/mocks/PRP_UI_Mock_v7_Plans.html §9, 2026-12-06): every saved plan, to change or delete.

public struct TemplateRow: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var detail: String
}

public struct TemplateRows: Equatable, Sendable, Codable {
    public var training: [TemplateRow]
    public var meals: [TemplateRow]
    public var days: [TemplateRow]
    public var weeks: [TemplateRow]
    public var macroWeeks: [TemplateRow]
    public static let empty = TemplateRows(training: [], meals: [], days: [], weeks: [], macroWeeks: [])
}




