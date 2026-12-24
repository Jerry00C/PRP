import Foundation
import HealthModel

public enum WeightUnit: String, Codable, Sendable, CaseIterable { case kg, lb }

/// Display copy for Train (Spec「Train 页」「Week 1 计划带来的展示规则」; wording from the mock).
/// Values are stored in kg / seconds / km/h and converted only here.
public struct TrainFormat: Sendable {
    public var weightUnit: WeightUnit
    public var runUnit: RunDisplayUnit
    public var timeZone: TimeZone

    public init(weightUnit: WeightUnit = .kg, runUnit: RunDisplayUnit = .kmh, timeZone: TimeZone = .current) {
        self.weightUnit = weightUnit; self.runUnit = runUnit; self.timeZone = timeZone
    }

    public static let poundsPerKg = 2.20462262185
    public static let kmPerMile = 1.609344

    // MARK: numbers

    static func n(_ v: Double) -> String { NumberText.plain(v) }

    /// "a" or "a–b" when b differs.
    public static func range(_ a: Double, _ b: Double?) -> String {
        guard let b, b != a else { return n(a) }
        return "\(n(a))–\(n(b))"
    }

    /// Rest: ≥ 60 s → "m:ss", else "Ns".
    public static func rest(_ sec: Double) -> String {
        let s = Int(sec.rounded())
        return s >= 60 ? "\(s / 60):\(String(format: "%02d", s % 60))" : "\(s)s"
    }

    /// Hold: ≥ 60 s → "N min" or "Nm Ss", else "Ns".
    public static func hold(_ sec: Double) -> String {
        let s = Int(sec.rounded())
        guard s >= 60 else { return "\(s)s" }
        return s % 60 == 0 ? "\(s / 60) min" : "\(s / 60)m \(s % 60)s"
    }

    public static func mmss(_ sec: Double) -> String {
        let s = Int(sec.rounded())
        return "\(s / 60):\(String(format: "%02d", s % 60))"
    }

    public func displayWeight(_ kg: Double) -> Double {
        let v = weightUnit == .lb ? kg * Self.poundsPerKg : kg
        return (v * 100).rounded() / 100
    }

    /// "32.5 kg"; 0 → "Bodyweight".
    public func weight(_ kg: Double) -> String {
        kg > 0 ? "\(Self.n(displayWeight(kg))) \(weightUnit.rawValue)" : "Bodyweight"
    }

    /// Speed (stored km/h) in the chosen unit, one decimal, without the label: 「11.5」.
    public func speed(_ kmh: Double) -> String {
        String(format: "%.1f", runUnit == .mph ? kmh / Self.kmPerMile : kmh)
    }

    /// 「km/h」 / 「mph」.
    public var speedLabel: String { runUnit.rawValue }

    /// 「11.5 km/h」.
    public func speedText(_ kmh: Double) -> String { "\(speed(kmh)) \(speedLabel)" }

    /// Incline: 「2%」「2.5%」.
    public static func incline(_ pct: Double) -> String { "\(n((pct * 10).rounded() / 10))%" }

    /// 「12:05」 for a run timer; 「1:02:05」 from an hour on.
    public static func timer(_ sec: Double) -> String {
        let s = max(0, Int(sec.rounded(.down)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }

    /// "HH:MM" of an ISO timestamp in the device time zone; "--:--" when missing.
    public func clock(_ iso: String?) -> String {
        guard let iso, let d = Self.parseISO(iso) else { return "--:--" }
        var c = Calendar(identifier: .gregorian); c.timeZone = timeZone
        let p = c.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", p.hour!, p.minute!)
    }

    public static func parseISO(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    // MARK: settings

    /// 「重量待定」 / 「Bodyweight」 / 「Bodyweight + 10 kg」 / 「32.5 kg」.
    public func weightText(_ s: SetsRepsSetting) -> String {
        if s.bodyweight == true { return "Bodyweight" + (s.weightKg > 0 ? " + \(weight(s.weightKg))" : "") }
        return s.weightKg > 0 ? weight(s.weightKg) : "重量待定"
    }

    /// Setting summary, e.g. 「3 × 12–15 · 重量待定 · RIR 2–3 · 休息 1:30」「2 × 30s/侧」「3 段 · 30 min」.
    /// `superset` = rounds of the superset: sets are the rounds and the variant's own rest is ignored.
    public func setting(_ setting: Setting, superset rounds: Int? = nil) -> String {
        switch setting {
        case .setsReps(var s):
            if let rounds { s.sets = rounds; s.restSec = 0 }
            var t = "\(s.sets) × \(Self.range(Double(s.reps), s.repsMax.map(Double.init)))\(s.perSide == true ? "/侧" : "")"
            t += " · \(weightText(s))"
            if s.isPrTest == true { t += " · PR test" }
            if let rir = s.rir { t += " · RIR \(Self.range(Double(s.rirMin ?? rir), Double(rir)))" }
            if s.restSec > 0 { t += " · 休息 \(Self.rest(s.restSec))" }
            return t
        case .timed(let s):
            let d = s.sets.map(\.seconds)
            let first = d.first ?? 0
            let body: String
            if d.allSatisfy({ $0 == first }) {
                body = first >= 60 && s.secondsMin == nil ? Self.hold(first)
                    : (s.secondsMin.map { "\(Self.n($0))–" } ?? "") + "\(Self.n(first))s"
            } else {
                body = d.map { "\(Self.n($0))s" }.joined(separator: " / ")
            }
            var t = "\(d.count) × \(body)\(s.perSide == true ? "/侧" : "")"
            if let r = s.restSec, r > 0 { t += " · 休息 \(Self.rest(r))" }
            return t
        case .run(let r):
            let lo = r.segments.reduce(0) { $0 + $1.minutes }
            let hi = r.segments.reduce(0) { $0 + ($1.minutesMax ?? $1.minutes) }
            return "\(r.segments.count) 段 · \(Self.range(lo, hi)) min"
        }
    }

    /// 「11.5 km/h · 2%」; no speed → 「速度待定」 (with the incline when there is one).
    public func segmentTarget(_ s: RunSegment) -> String {
        var p = [s.speedKmh.map(speedText) ?? "速度待定"]
        if let i = s.inclinePct { p.append(Self.incline(i)) }
        return p.joined(separator: " · ")
    }

    /// 「Warm-up 5′ · 6.0 km/h · 1%」「Long Easy Run 40–50′ · 速度待定」.
    public func segment(_ s: RunSegment) -> String {
        "\(s.name) \(Self.range(s.minutes, s.minutesMax))′ · \(segmentTarget(s))"
    }
}

public enum TrainRules {
    public static func exerciseIds(_ w: Workout, state: HealthState) -> [String] {
        if let id = w.exerciseId { return [id] }
        return w.supersetExerciseId.flatMap { state.superset($0)?.exerciseIds } ?? []
    }

    /// Spec 派生计算 estSec: setsReps sets × (40 s + rest); superset rounds × 40 s per variant + rounds × rest;
    /// timed Σ(seconds + rest); run Σ minutes × 60.
    public static func estimatedSeconds(_ w: Workout, state: HealthState) -> Double {
        let ss = w.supersetExerciseId.flatMap { state.superset($0) }
        var t = ss.map { Double($0.rounds) * ($0.restBetweenRoundsSec ?? 0) } ?? 0
        for id in exerciseIds(w, state: state) {
            guard let x = state.exercise(id) else { continue }
            switch x.setting {
            case .setsReps(let s):
                t += ss.map { Double($0.rounds) * 40 } ?? Double(s.sets) * (40 + s.restSec)
            case .timed(let s):
                t += s.sets.reduce(0) { $0 + $1.seconds + (s.restSec ?? 0) }
            case .run(let r):
                t += r.segments.reduce(0) { $0 + $1.minutes * 60 }
            }
        }
        return t
    }
}
