import Foundation
import HealthModel

// Treadmill runs (docs/mocks/PRP_UI_Mock_v4_YogaRun.html §2, 2026-11-29): a count-up timer, the plan's segments above it
// as a guide, and speed / incline and heart-rate entries stamped with the timer's time. Stored in km/h.

/// A typed number box: empty, a value, or not valid.
public enum FieldParse: Equatable, Sendable {
    case empty
    case value(Double)
    case invalid

    public var value: Double? { if case .value(let v) = self { v } else { nil } }
}

/// One plan row above the run timer.
public struct RunPlanRow: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case past, current, upcoming }
    public var name: String
    public var range: String           // 「5–25′」
    public var target: String          // 「11.5 km/h · 2%」
    public var note: String?
    public var phase: Phase
}

public struct RunPlanView: Equatable, Sendable {
    public var title: String           // 「计划 · 30 min」
    public var rows: [RunPlanRow]
    public var overrun: String?        // 「已超过计划 +2:10」
}

public enum RunRules {
    public static let speedKmh: ClosedRange<Double> = 1...25
    public static let incline: ClosedRange<Double> = 0...15
    public static let bpm: ClosedRange<Int> = 30...250
    public static let distanceKm: ClosedRange<Double> = 0.01...100

    static func number(_ input: String) -> Double? {
        let v = input.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "，", with: ".").replacingOccurrences(of: ",", with: ".")
        return Double(v)
    }

    /// Speed in the display unit → km/h (two decimals); 1–25 km/h.
    public static func parseSpeed(_ input: String, unit: RunDisplayUnit) -> FieldParse {
        let t = input.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "km/h", with: "").replacingOccurrences(of: "mph", with: "")
        guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return .empty }
        guard let n = number(t) else { return .invalid }
        let kmh = ((unit == .mph ? n * TrainFormat.kmPerMile : n) * 100).rounded() / 100
        return speedKmh.contains(kmh) ? .value(kmh) : .invalid
    }

    /// Incline 0–15 %, decimals allowed, an optional %.
    public static func parseIncline(_ input: String) -> FieldParse {
        let t = input.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "％", with: "")
        guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return .empty }
        guard let n = number(t), incline.contains(n) else { return .invalid }
        return .value(n)
    }

    /// Heart rate 30–250 bpm, whole numbers.
    public static func parseBPM(_ input: String) -> FieldParse {
        let t = input.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return .empty }
        guard let n = Int(t), bpm.contains(n) else { return .invalid }
        return .value(Double(n))
    }

    /// Distance in km, more than 0 and at most 100.
    public static func parseDistance(_ input: String) -> FieldParse {
        let t = input.replacingOccurrences(of: "km", with: "")
        guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return .empty }
        guard let n = number(t), distanceKm.contains(n) else { return .invalid }
        return .value((n * 100).rounded() / 100)
    }

    /// 「30:12」 (mm:ss) or 「1:02:05」 → seconds; up to 10 hours.
    public static func parseClock(_ input: String) -> FieldParse {
        let t = input.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "：", with: ":")
        guard !t.isEmpty else { return .empty }
        let p = t.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let v = p.compactMap { Int($0) }
        guard (2...3).contains(p.count), p.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) }), v.count == p.count,
              p.dropFirst().allSatisfy({ $0.count == 2 }), v.allSatisfy({ $0 >= 0 }), v.dropFirst().allSatisfy({ $0 < 60 }) else {
            return .invalid
        }
        let sec = v.reduce(0) { $0 * 60 + $1 }
        return sec <= 36000 ? .value(Double(sec)) : .invalid
    }

    public static func averageHeart(_ log: [HeartEntry]) -> Int? {
        log.isEmpty ? nil : Int((Double(log.reduce(0) { $0 + $1.bpm }) / Double(log.count)).rounded())
    }

    public static func maxHeart(_ log: [HeartEntry]) -> Int? { log.map(\.bpm).max() }

    /// The run record of a workout, if it has one.
    public static func record(_ w: Workout) -> RunRecord? {
        for case .run(_, let r) in w.actual ?? [] { return r }
        return nil
    }

    /// The run record of a session (one run workout per run session).
    public static func record(session id: String, state: HealthState) -> RunRecord? {
        state.workouts.filter { $0.sessionId == id }.compactMap(record).first
    }

    /// The plan above the timer: each segment's time range and target; the one the timer is in is current.
    public static func planView(_ segments: [RunSegment], elapsed: Double, format: TrainFormat) -> RunPlanView {
        var start = 0.0, rows: [RunPlanRow] = []
        for g in segments {
            let end = start + g.minutes
            let phase: RunPlanRow.Phase = elapsed >= end * 60 ? .past : elapsed >= start * 60 ? .current : .upcoming
            rows.append(RunPlanRow(name: g.name, range: "\(TrainFormat.n(start))–\(TrainFormat.n(end))′",
                                   target: format.segmentTarget(g), note: g.note, phase: phase))
            start = end
        }
        let lo = segments.reduce(0) { $0 + $1.minutes }, hi = segments.reduce(0) { $0 + ($1.minutesMax ?? $1.minutes) }
        let over = elapsed - lo * 60
        return RunPlanView(title: "计划 · \(TrainFormat.range(lo, hi)) min", rows: rows,
                           overrun: over >= 1 && !segments.isEmpty ? "已超过计划 +\(TrainFormat.mmss(over.rounded(.down)))" : nil)
    }

    /// Plan length in seconds (lower end).
    public static func plannedSeconds(_ segments: [RunSegment]) -> Double { segments.reduce(0) { $0 + $1.minutes * 60 } }
}

extension TrainFormat {
    /// 「30:12 · 5.2 km · ♥ 142」 (distance / heart rate only when there are some).
    public func runSummary(_ r: RunRecord) -> String {
        var p = [Self.timer(r.durationSec)]
        if let km = r.distanceKm { p.append("\(Self.n(km)) km") }
        if let hr = RunRules.averageHeart(r.heartLog) { p.append("♥ \(hr)") }
        return p.joined(separator: " · ")
    }

    /// 「11.8 · 2.5%」 — a speed / incline entry without the unit (the column header has it).
    public func speedEntry(_ e: SpeedEntry) -> String {
        speed(e.speedKmh) + (e.inclinePct.map { " · " + Self.incline($0) } ?? "")
    }
}
