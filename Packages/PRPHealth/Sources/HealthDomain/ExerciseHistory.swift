import Foundation
import HealthModel

// 动作页的历史记录 (docs/mocks/PRP_UI_Mock_v7_Plans.html §3, 2026-12-06): at the bottom of each exercise page, the past
// trainings of this exercise — this variant and its other variants together, newest first, 4 at a time. The tabs
// 「全部 / 这个变体 / 其他变体」 only sort the cards already loaded.

public struct SetChip: Equatable, Sendable, Codable {
    public var text: String            // 「45×4」「×10」「60s」
    public var best: Bool
    public init(text: String, best: Bool) { self.text = text; self.best = best }
}

public struct HistoryCard: Equatable, Sendable, Identifiable, Codable {
    public var id: String              // workout id
    public var date: String
    public var day: String             // 「28」
    public var month: String           // 「11月」
    public var weekday: String         // 「周六」
    public var variant: String
    public var isThisVariant: Bool
    public var feel: Feel?
    public var sets: [SetChip]
    public var summary: String         // 「最好 45×4 · 总量 528 kg」, a run's 「30:12 · 5.2 km · ♥ 142」
    public var skipReason: String?
}

public struct HistoryPage: Equatable, Sendable, Codable {
    public var cards: [HistoryCard]
    public var hasMore: Bool
}

/// The folded line: how many times, 「上次 11/28 · 最好 45 kg × 4」.
public struct HistoryFold: Equatable, Sendable, Codable {
    public var count: Int
    public var text: String
    public init(count: Int, text: String) { self.count = count; self.text = text }
}

