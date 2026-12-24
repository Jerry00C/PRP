import Foundation
import HealthModel

// Mine → 动作库 (Spec「Mine」, mock mineLib / catModal / addVariant).

public struct LibraryRow: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var type: CategoryType
    public var subtitle: String
    public var pr: String?
    public var hasVideo: Bool
}

/// The category dialog's fields.
public struct CategoryDraft: Equatable, Sendable, Codable {
    public var id: String?
    public var name: String
    public var type: CategoryType
    public var muscles: String
    public var cue: String
    public var prKg: Double?
    public var videoURL: String
    public var removeVideo = false

    public init(id: String?, name: String, type: CategoryType, muscles: String, cue: String, prKg: Double?, videoURL: String) {
        self.id = id; self.name = name; self.type = type; self.muscles = muscles; self.cue = cue; self.prKg = prKg; self.videoURL = videoURL
    }

    public init(category c: ExerciseCategory) {
        let url: String = switch c.video { case .youtube(_, let u)?: u; case .url(let u)?: u; default: "" }
        self.init(id: c.id, name: c.name, type: c.type, muscles: c.targetMuscle.joined(separator: ", "), cue: c.cue ?? "", prKg: c.prKg, videoURL: url)
    }
}

public struct SetsRepsForm: Equatable, Sendable {
    public var sets: Int? = 3
    public var reps: Int? = 10
    public var repsMax: Int?
    public var weightKg: Double?
    public var rir: Int? = 3
    public var rirMin: Int?
    public var restSec: Double? = 90
    public var perSide = false
    public var bodyweight = false
    public var prTest = false
    public init() {}
}

public enum VariantForm: Equatable, Sendable {
    case setsReps(SetsRepsForm)
    case timed(durations: String, restSec: Double?)
    case run(lines: String)             // one segment per line: 名称 分钟 [速度 [km/h|mph]] [坡度%]
}

public enum MineRules {
    /// Foods the user made (as opposed to the built-in ones) have ids starting with 「ing_」.
    public static let customPrefix = "ing_"
    public static func isCustom(_ id: String) -> Bool { id.hasPrefix(customPrefix) }
}
