import Foundation
import HealthModel

// 训练结束后 (docs/mocks/PRP_UI_Mock_v7_Plans.html §5, 2026-12-06): the variants that went differently can be saved —
// as a new variant or into the old one — with every value editable first; the record of this training stays as it
// is. The training can be saved as a template and later added to a day in one tap.

public struct CompareRow: Equatable, Sendable, Codable {
    public var key: String
    public var plan: String
    public var actual: String
    public var differs: Bool
    public init(key: String, plan: String, actual: String, differs: Bool) { self.key = key; self.plan = plan; self.actual = actual; self.differs = differs }
}

/// One exercise of a finished training that did not go as planned.
public struct VariantDiff: Equatable, Sendable, Identifiable, Codable {
    public var id: String { workoutId + "/" + exerciseId }
    public var workoutId: String
    public var exerciseId: String
    public var name: String            // the exercise
    public var variant: String
    public var member: String?         // 「超级组 A1」
    public var rows: [CompareRow]
    public var date: String
}

/// Page 2: one variant to save.
public struct VariantSaveDraft: Equatable, Sendable, Codable {
    public var exerciseId: String
    public var asNew: Bool
    public var name: String
    public var form: VariantForm
    /// How many planned workouts use the old variant (from the backend's draft; not sent back).
    public var plannedUses: Int?
    public init(exerciseId: String, asNew: Bool, name: String, form: VariantForm, plannedUses: Int? = nil) {
        self.exerciseId = exerciseId; self.asNew = asNew; self.name = name; self.form = form; self.plannedUses = plannedUses
    }
}

/// Page 3 / 模板管理: a training template as typed.
public struct SessionTemplateDraft: Equatable, Sendable, Codable {
    public var id: String?
    public var name: String
    public var type: CategoryType
    public var title: String
    public var plannedStart: String
    public var plannedMin: String
    public var video: SessionVideo?
    public var items: [TemplateItem]
    public init(id: String? = nil, name: String, type: CategoryType, title: String, plannedStart: String, plannedMin: String,
                video: SessionVideo? = nil, items: [TemplateItem]) {
        self.id = id; self.name = name; self.type = type; self.title = title; self.plannedStart = plannedStart
        self.plannedMin = plannedMin; self.video = video; self.items = items
    }
}

/// A card of 「用保存的训练」.
public struct TemplateCard: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var type: CategoryType
    public var tag: String             // 力量 / 跑步 / 瑜伽
    public var minutes: String         // 「60 min」 or ""
    public var lines: [String]         // the first 3 items
    public var more: Int
    public var saved: String           // 「12/05 存」
    public var uses: String            // 「用过 2 次」 or ""
}

public enum TrainSave {
    public static func typeName(_ t: CategoryType) -> String { [CategoryType.weight: "力量", .yoga: "瑜伽", .run: "跑步"][t]! }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
