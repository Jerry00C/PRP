import Foundation
import HealthModel

// 动作库 · 超级组 (docs/mocks/PRP_UI_Mock_v7_Plans.html §1, 2026-12-06): see, change and delete supersets.
// In a superset the rounds are the sets: 1 round = one set of each exercise, then the rest between rounds;
// a variant's own set count and rest are not used.

public struct SupersetLibraryRow: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var detail: String          // 「2 个动作 · 3 轮 · 每轮休息 1:15–1:30」
    public var uses: Int               // workouts (planned or done) that use it
}

public struct SupersetMember: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var tag: String             // A1, A2 …
    public var name: String            // the exercise
    public var variant: String
    public var detail: String          // 「每轮 8–12 · 30 kg · RIR 2」
}

/// The superset dialog as typed.
public struct SupersetDraft: Equatable, Sendable, Codable {
    public var id: String
    public var name: String
    public var exerciseIds: [String]
    public var rounds: String
    public var rest: String
    public init(id: String, name: String, exerciseIds: [String], rounds: String, rest: String) {
        self.id = id; self.name = name; self.exerciseIds = exerciseIds; self.rounds = rounds; self.rest = rest
    }
}

