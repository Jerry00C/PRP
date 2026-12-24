import Foundation
import HealthModel

// 跑步 (docs/mocks/PRP_UI_Mock_v7_Plans.html §4, 2026-12-06): the countdown's input, each speed / heart entry's time range
// (typed in minutes at Finish; default = until the next entry) and 「上一次」 of the same run plan.

/// From minute `from` to minute `to`.
public struct MinuteRange: Codable, Equatable, Sendable {
    public var from: Int
    public var to: Int
    public init(from: Int, to: Int) { self.from = from; self.to = to }
}

/// The ranges typed at Finish for one run, in the logs' order.
public struct RunRanges: Codable, Equatable, Sendable {
    public var speed: [MinuteRange]
    public var heart: [MinuteRange]
    public init(speed: [MinuteRange], heart: [MinuteRange]) { self.speed = speed; self.heart = heart }
}

/// One block of 「上一次」: a time range, its value and how high it is among the others (0…1).
public struct RunSeg: Equatable, Sendable, Codable {
    public var fromSec: Double
    public var toSec: Double
    public var label: String           // 「11.5」「142」
    public var sub: String             // 「2%」 (speed only)
    public var level: Double
}

public struct LastRunView: Equatable, Sendable, Codable {
    public var title: String           // 「30 min · Z2 · 11/23 周一」
    public var feel: Feel?
    public var duration: String
    public var distance: String        // 「4.3」, 「—」
    public var avgSpeed: String        // 「8.5」, 「—」
    public var avgHeart: String        // 「134」, 「—」
    public var durationSec: Double
    public var speed: [RunSeg]
    public var heart: [RunSeg]
    public var speedUnit: String
}

extension RunRules {
    /// The countdown typed as digits (「400」 = 4:00) or 「m:ss」; 0:01–99:59.
    public static func parseCountdown(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "：", with: ":")
        let m: Int, s: Int
        if t.contains(":") {
            let p = t.split(separator: ":", omittingEmptySubsequences: false)
            guard p.count == 2, let a = Int(p[0]), let b = Int(p[1]), p[1].count == 2 else { return nil }
            m = a; s = b
        } else {
            guard !t.isEmpty, t.count <= 4, let v = Int(t) else { return nil }
            m = v / 100; s = v % 100
        }
        guard (0...99).contains(m), (0...59).contains(s), m * 60 + s > 0 else { return nil }
        return Double(m * 60 + s)
    }

    /// Default ranges: from the entry's minute to the next entry's (the last one to the end).
    public static func defaultRanges(_ at: [Double], durationSec: Double) -> [MinuteRange] {
        let starts = at.map { Int(($0 / 60).rounded()) }
        let end = Int((durationSec / 60).rounded(.up))
        return starts.enumerated().map { i, f in MinuteRange(from: f, to: i + 1 < starts.count ? starts[i + 1] : end) }
    }

    /// Each range within 0…end (minutes) with from < to; one kind's ranges may not overlap (gaps are fine).
    public static func checkRanges(_ r: [MinuteRange], durationSec: Double) -> String? {
        let end = Int((durationSec / 60).rounded(.up))
        if r.contains(where: { $0.from < 0 || $0.to > end || $0.from >= $0.to }) { return "每段要 0–\(end) 分钟，开始早于结束" }
        let sorted = r.sorted { $0.from < $1.from }
        for i in sorted.indices.dropFirst() where sorted[i].from < sorted[i - 1].to { return "时间段不能重叠" }
        return nil
    }

    /// The ranges into the record (seconds, the end at most the run's time).
    public static func applyRanges(_ r: RunRecord, speed: [MinuteRange], heart: [MinuteRange]) -> RunRecord {
        var x = r
        func sec(_ m: Int) -> Double { min(Double(m * 60), r.durationSec) }
        for i in x.speedLog.indices where i < speed.count { x.speedLog[i].fromSec = sec(speed[i].from); x.speedLog[i].toSec = sec(speed[i].to) }
        for i in x.heartLog.indices where i < heart.count { x.heartLog[i].fromSec = sec(heart[i].from); x.heartLog[i].toSec = sec(heart[i].to) }
        return x
    }

    /// 「上一次」: the newest done run of this plan (variant), not `excludingSession`.
    public static func lastRun(exerciseId: String, excludingSession: String?, state s: HealthState, format: TrainFormat) -> LastRunView? {
        let done = s.workouts.compactMap { w -> (TrainingSession, RunRecord)? in
            guard w.sessionId != excludingSession, w.status == .done, let se = s.session(w.sessionId), se.status == .done else { return nil }
            for case let .run(ex, r) in w.actual ?? [] where ex == exerciseId { return (se, r) }
            return nil
        }.sorted { ($0.0.date, $0.0.finishedAt ?? "") > ($1.0.date, $1.0.finishedAt ?? "") }
        guard let (se, r) = done.first else { return nil }
        return runView(r, session: se, name: s.exercise(exerciseId)?.name ?? "跑步", format: format)
    }

    /// A run record as 「上一次」 shows it (also the run card of a training's detail).
    public static func runView(_ r: RunRecord, session se: TrainingSession, name: String, format: TrainFormat) -> LastRunView {
        func ranges(_ at: [Double], _ from: [Double?], _ to: [Double?]) -> [(Double, Double)] {
            at.indices.map { i in (from[i] ?? at[i], to[i] ?? (i + 1 < at.count ? at[i + 1] : r.durationSec)) }
        }
        func level(_ v: Double, _ all: [Double]) -> Double {
            guard let lo = all.min(), let hi = all.max(), hi > lo else { return 1 }
            return (v - lo) / (hi - lo)
        }
        let sr = ranges(r.speedLog.map(\.atSec), r.speedLog.map(\.fromSec), r.speedLog.map(\.toSec))
        let speeds = r.speedLog.map(\.speedKmh)
        let speed = r.speedLog.indices.map { i in
            RunSeg(fromSec: sr[i].0, toSec: sr[i].1, label: format.speed(speeds[i]),
                   sub: r.speedLog[i].inclinePct.map(TrainFormat.incline) ?? "", level: level(speeds[i], speeds))
        }
        let hr = ranges(r.heartLog.map(\.atSec), r.heartLog.map(\.fromSec), r.heartLog.map(\.toSec))
        let bpms = r.heartLog.map { Double($0.bpm) }
        let heart = r.heartLog.indices.map { i in RunSeg(fromSec: hr[i].0, toSec: hr[i].1, label: "\(r.heartLog[i].bpm)", sub: "", level: level(bpms[i], bpms)) }
        let avg = r.distanceKm.flatMap { d in r.durationSec > 0 ? format.speed(d / (r.durationSec / 3600)) : nil } ?? "—"
        let wd = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"][HealthDate.weekday(se.date) - 1]
        return LastRunView(title: "\(name) · \(HealthDate.short(se.date)) \(wd)", feel: se.feel,
                           duration: TrainFormat.timer(r.durationSec), distance: r.distanceKm.map { String(format: "%g", ($0 * 10).rounded() / 10) } ?? "—",
                           avgSpeed: avg, avgHeart: averageHeart(r.heartLog).map(String.init) ?? "—", durationSec: r.durationSec,
                           speed: speed, heart: heart, speedUnit: format.speedLabel)
    }

    /// 「上次这个时候」: speed · incline and heart at `sec` of the last run.
    public static func lastRunAt(_ v: LastRunView, sec: Double) -> String? {
        let sp = v.speed.last { $0.fromSec <= sec && sec < $0.toSec }
        let hr = v.heart.last { $0.fromSec <= sec && sec < $0.toSec }
        var parts: [String] = []
        if let sp { parts.append("\(sp.label) \(v.speedUnit)" + (sp.sub.isEmpty ? "" : " · \(sp.sub)")) }
        if let hr { parts.append("♥ \(hr.label)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
