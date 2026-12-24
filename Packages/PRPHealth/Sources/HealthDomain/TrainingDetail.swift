import Foundation
import HealthModel

// 训练历史 · 点开一次训练 (docs/mocks/PRP_UI_Mock_v7_Plans.html §6b H1–H2, 2026-12-06): a big date, type, feel, title and
// time; four numbers; one card per exercise with a chip per set (best highlighted), a round table for a superset and
// the speed / heart lanes for a run.

public struct DetailStat: Equatable, Sendable, Codable { public var value: String; public var label: String }

public struct SupersetRound: Equatable, Sendable, Codable { public var tag: String; public var chips: [String] }

public struct DetailCard: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var variant: String
    public var total: String?
    public var chips: [SetChip] = []
    public var rounds: [SupersetRound] = []
    public var run: LastRunView?
    public var skipReason: String?
}

public struct TrainingDetail: Equatable, Sendable, Codable {
    public var day: String
    public var month: String
    public var weekday: String
    public var tag: String
    public var feel: Feel?
    public var title: String
    public var time: String
    public var stats: [DetailStat]
    public var cards: [DetailCard]

}
