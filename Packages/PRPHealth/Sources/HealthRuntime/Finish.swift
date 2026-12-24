import Foundation
import HealthModel
import HealthDomain

public struct FinishNote: Equatable, Sendable {
    public var title: String
    public var detail: String
    public var hint: String
    public init(title: String, detail: String, hint: String) { self.title = title; self.detail = detail; self.hint = hint }
}

/// A run's line in the Finish dialog: the timer total and how many entries will be saved.
public struct RunFinishInfo: Equatable, Sendable {
    public var durationSec: Double
    public var speedCount: Int
    public var heartCount: Int
    public init(durationSec: Double, speedCount: Int, heartCount: Int) {
        self.durationSec = durationSec; self.speedCount = speedCount; self.heartCount = heartCount
    }
    /// 「速度 / 坡度 5 条 · 心率 5 条（都会保存）」
    public var countText: String { "速度 / 坡度 \(speedCount) 条 · 心率 \(heartCount) 条（都会保存）" }
}

/// One row of the Finish dialog (Spec「提交」): what will be recorded and what will not.
public struct FinishItem: Equatable, Sendable {
    public var workoutId: String
    public var name: String
    public var recorded: Int
    public var total: Int
    public var notes: [FinishNote]
    /// Run pages only.
    public var run: RunFinishInfo?

    public var skipped: Bool { recorded == 0 }
    /// 「1/3 · → done」 / 「0/3 · → Skipped」
    public var countText: String { "\(recorded)/\(total) · → \(skipped ? "Skipped" : "done")" }
}

public struct FinishSummary: Equatable, Sendable {
    public var items: [FinishItem]
}


extension TrainingRuntime {
    func name(of id: String) -> String {
        guard let w = state.workouts.first(where: { $0.id == id }) else { return "未知动作" }
        return w.supersetExerciseId.flatMap { state.superset($0)?.name }
            ?? w.exerciseId.flatMap { state.exercise($0) }.flatMap { state.category($0.categoryId)?.name } ?? "未知动作"
    }

    /// 「Session 2 · 力量 · 3 项 · 12:34」
    public func finishHeader(at now: Date) -> String {
        let cn: [CategoryType: String] = [.weight: "力量", .yoga: "瑜伽", .run: "跑步"]
        let s = Int(seconds(at: now))
        return "Session \(session.order + 1) · \(cn[session.type]!) · \(active.workoutIds.count) 项 · "
            + String(format: "%02d:%02d", s / 60, s % 60)
    }

    public func finishSummary(at now: Date = Date()) -> FinishSummary {
        FinishSummary(items: active.workoutIds.map { id in
            let rs = active.drafts[id] ?? []
            let isSuperset = state.workouts.first { $0.id == id }?.supersetExerciseId != nil
            var total = 0, recorded = 0
            var notes: [FinishNote] = [], unfinished: [String] = [], timedSets = false, run: RunFinishInfo?
            for (ri, r) in rs.enumerated() {
                switch r {
                case .strength(_, let sets):
                    total += sets.count; recorded += sets.filter(\.done).count
                    unfinished += sets.indices.filter { !sets[$0].done }.map { isSuperset ? "A\(ri + 1) 第 \($0 + 1) 轮" : "第 \($0 + 1) 组" }
                case .timed(_, let sets):
                    timedSets = true
                    total += sets.count; recorded += sets.filter(\.done).count
                    unfinished += sets.indices.filter { !sets[$0].done }.map { "第 \($0 + 1) 组" }
                case .run(_, let d):
                    let sec = seconds(at: now).rounded(.down)
                    total += 1
                    if sec > 0 || !d.speedLog.isEmpty || !d.heartLog.isEmpty { recorded += 1 }
                    run = RunFinishInfo(durationSec: sec, speedCount: d.speedLog.count, heartCount: d.heartLog.count)
                }
            }
            if !unfinished.isEmpty {
                notes.append(timedSets
                    ? FinishNote(title: "\(unfinished.count) 组未完成 → 不记录", detail: unfinished.joined(separator: "、"),
                                 hint: "要补，点 Back 回去计时完成这一组")
                    : FinishNote(title: "\(unfinished.count) 组没有打勾 → 不记录", detail: unfinished.joined(separator: "、"),
                                 hint: "填的数字还在，要算就点 Back 回去打勾 ✓"))
            }
            // An item with nothing recorded shows the Skipped card instead of the notes.
            return FinishItem(workoutId: id, name: name(of: id), recorded: recorded, total: total,
                              notes: recorded > 0 ? notes : [], run: run)
        })
    }


}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
