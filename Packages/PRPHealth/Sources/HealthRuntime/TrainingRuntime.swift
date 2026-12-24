import Foundation
import HealthModel
import HealthDomain

public struct RuntimeError: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

extension Result where Failure == RuntimeError {
    public var failureMessage: String? { if case .failure(let e) = self { e.message } else { nil } }
}

public enum RuntimeEvent: Equatable, Sendable {
    /// Vibrate + sound; show the message as a toast when there is one.
    case targetReached(message: String?)
    case toast(String)
}

public struct RestSuggestion: Equatable, Sendable {
    public var minSec: Double?
    public var sec: Double
    public init(minSec: Double?, sec: Double) { self.minSec = minSec; self.sec = sec }
    /// 「建议 1:15–1:30」
    public var text: String {
        "建议 " + (minSec.map { $0 != sec ? "\(TrainFormat.rest($0))–" : "" } ?? "") + TrainFormat.rest(sec)
    }
}

public struct TimerDisplay: Equatable, Sendable {
    public var text: String
    public var over: Bool
    public init(text: String, over: Bool) { self.text = text; self.over = over }
}

public struct PageBar: Equatable, Sendable {
    public var workoutId: String
    public var name: String
    public var weight: Int
    public var complete: Bool
    public var current: Bool
}

public enum PageKind: Equatable, Sendable { case strength, superset, timed, run }

/// Spec「统一的训练流程」: one page per workout, free paging, timers need Start, leaving a running timer voids it,
/// only Finish → Save writes records. Pure: time comes in as `Date`; the caller persists `active` after each call.
public struct TrainingRuntime: Equatable, Sendable {
    public let state: HealthState
    public var active: ActiveSession

    public init(state: HealthState, active: ActiveSession) { self.state = state; self.active = active }

    public var finishInput: FinishInput {
        get { active.finishInput }
        set { active.finishInput = newValue }
    }

    // MARK: start

    public static func start(_ sessionId: String, state: HealthState, at now: Date,
                             timeZone: TimeZone = .current) -> Result<(TrainingRuntime, HealthChanges), RuntimeError> {
        guard var s = state.session(sessionId) else { return .failure(RuntimeError("找不到这次训练")) }
        guard s.type != .yoga else { return .failure(RuntimeError("瑜伽不用开始，做完直接记录")) }
        if state.sessions.contains(where: { $0.status == .inProgress && $0.id != sessionId }) {
            return .failure(RuntimeError("请先完成或退出当前训练"))
        }
        let ws = state.workouts.filter { $0.sessionId == sessionId && $0.status != .done }.sorted { $0.order < $1.order }
        guard s.status != .done, !ws.isEmpty else { return .failure(RuntimeError("已完成 ✓")) }
        s.status = .inProgress
        s.startedAt = s.startedAt ?? TrainingRules.timestamp(now, timeZone: timeZone)
        var c = HealthChanges()
        c.sessions = [s]
        let after = state.applying(c)
        var drafts: [String: [DraftRecord]] = [:]
        for w in ws { drafts[w.id] = Self.draft(for: w, state: after) }
        // A run's clock is its timer: it waits for ▶ Start (mock v4 §2).
        var rt = TrainingRuntime(state: after, active: ActiveSession(sessionId: sessionId, workoutIds: ws.map(\.id), index: 0,
                                                                     cursor: 0, clock: 0, runningSince: s.type == .run ? nil : now,
                                                                     drafts: drafts))
        rt.active.cursor = rt.initialCursor(0)
        return .success((rt, c))
    }

    /// Drafts prefilled from the variant: target weight (empty when 重量待定), reps = upper end, RIR = planned (upper end).
    static func draft(for w: Workout, state: HealthState) -> [DraftRecord] {
        let ss = w.supersetExerciseId.flatMap { state.superset($0) }
        return TrainRules.exerciseIds(w, state: state).compactMap { id -> DraftRecord? in
            guard let x = state.exercise(id) else { return nil }
            switch x.setting {
            case .setsReps(let s):
                let n = ss?.rounds ?? s.sets
                let kg: Double? = s.weightKg > 0 ? s.weightKg : (s.bodyweight == true ? 0 : nil)
                return .strength(exerciseId: id, sets: (0..<n).map { _ in StrengthSetDraft(weightKg: kg, reps: s.repsMax ?? s.reps, rir: s.rir) })
            case .timed(let s):
                let n = ss?.rounds ?? s.sets.count
                return .timed(exerciseId: id, sets: (0..<n).map { j in
                    TimedSetDraft(target: s.sets[min(j, s.sets.count - 1)].seconds * (s.perSide == true ? 2 : 1), seconds: nil, done: false)
                })
            case .run:
                return .run(exerciseId: id, log: RunDraft())
            }
        }
    }

    // MARK: queries

    public var session: TrainingSession { state.session(active.sessionId)! }
    public var workoutId: String { active.workoutIds[active.index] }
    public var workout: Workout { state.workouts.first { $0.id == workoutId }! }
    public var records: [DraftRecord] { active.drafts[workoutId] ?? [] }
    public var isTiming: Bool { active.timer != nil }
    public var isPaused: Bool { active.runningSince == nil }

    public func seconds(at now: Date) -> Double {
        active.clock + (active.runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    public func timerElapsed(at now: Date) -> Double? { active.timer.map { seconds(at: now) - $0.mark } }

    public var pageKind: PageKind {
        if workout.supersetExerciseId != nil { return .superset }
        switch records.first {
        case .timed?: return .timed
        case .run?: return .run
        default: return .strength
        }
    }

    public func exercise(record ri: Int) -> Exercise? {
        ri < records.count ? state.exercise(records[ri].exerciseId) : nil
    }

    public func category(record ri: Int) -> ExerciseCategory? { exercise(record: ri).flatMap { state.category($0.categoryId) } }

    public var superset: SupersetExercise? { workout.supersetExerciseId.flatMap { state.superset($0) } }

    public func strengthSets(workout id: String, record ri: Int) -> [StrengthSetDraft] {
        guard let r = active.drafts[id], ri < r.count, case .strength(_, let s) = r[ri] else { return [] }
        return s
    }

    public func timedSets(workout id: String) -> [TimedSetDraft] {
        guard case .timed(_, let s)? = active.drafts[id]?.first else { return [] }
        return s
    }

    public func runDraft(workout id: String) -> RunDraft {
        guard case .run(_, let d)? = active.drafts[id]?.first else { return RunDraft() }
        return d
    }

    public var runPlan: [RunSegment] {
        guard case .run(let r)? = exercise(record: 0)?.setting else { return [] }
        return r.segments
    }

    func isComplete(_ id: String) -> Bool {
        (active.drafts[id] ?? []).allSatisfy {
            switch $0 {
            case .strength(_, let s): s.allSatisfy(\.done)
            case .timed(_, let s): s.allSatisfy(\.done)
            case .run(_, let d): !d.speedLog.isEmpty || !d.heartLog.isEmpty
            }
        }
    }

    /// 「S2 · 第 1 / 3 项」
    public var topTitle: String { "S\(session.order + 1) · 第 \(active.index + 1) / \(active.workoutIds.count) 项" }

    public var completedPages: Int { active.workoutIds.filter(isComplete).count }

    /// Progress bars sized by estimated duration (minutes, at least 1).
    public var pageBars: [PageBar] {
        active.workoutIds.enumerated().compactMap { n, id in
            guard let w = state.workouts.first(where: { $0.id == id }) else { return nil }
            let name = w.supersetExerciseId.flatMap { state.superset($0)?.name }
                ?? w.exerciseId.flatMap { state.exercise($0) }.flatMap { state.category($0.categoryId)?.name } ?? "未知动作"
            return PageBar(workoutId: id, name: name, weight: max(1, Int((TrainRules.estimatedSeconds(w, state: state) / 60).rounded())),
                           complete: isComplete(id), current: n == active.index)
        }
    }

    // MARK: clock

    public mutating func pause(at now: Date) {
        guard active.runningSince != nil else { return }
        active.clock = seconds(at: now); active.runningSince = nil
    }

    public mutating func resume(at now: Date) { if active.runningSince == nil { active.runningSince = now } }

    /// Resume after Exit: the session clock goes on, except a run's, which is its timer and waits for ▶ Start.
    public mutating func reopen(at now: Date) { if session.type != .run { resume(at: now) } }

    /// Exit → Save & exit: still inProgress, drafts kept, clock paused, the running set / segment is voided.
    public mutating func exit(at now: Date) {
        pause(at: now); pauseCountdown(at: now); active.timer = nil; active.restUntil = nil
    }

    public mutating func heartbeat(at now: Date) { active.heartbeat = now }
    public mutating func didEnterBackground(at now: Date) { active.hiddenAt = now; active.heartbeat = now }
    public mutating func didBecomeActive() { active.hiddenAt = nil }

    /// Cold start with a training that was running: pause it at the moment the App went to the background
    /// (or the last heartbeat); the running set / segment is voided.
    public static func recover(_ a: ActiveSession) -> (ActiveSession, String?) {
        var a = a
        defer { a.hiddenAt = nil }
        if var cd = a.countdown, let since = cd.runningSince {             // the countdown stops where the App went away
            let end = max(since, a.hiddenAt ?? a.heartbeat ?? since)
            cd.leftSec = max(0, cd.leftSec - end.timeIntervalSince(since)); cd.runningSince = nil; a.countdown = cd
        }
        guard let since = a.runningSince else { a.hiddenAt = nil; return (a, nil) }
        let end = max(since, a.hiddenAt ?? a.heartbeat ?? since)
        a.clock += end.timeIntervalSince(since)
        a.runningSince = nil
        let wasTiming = a.timer != nil
        a.timer = nil; a.restUntil = nil; a.hiddenAt = nil
        return (a, "App 被关闭过，训练已暂停" + (wasTiming ? " · 当时的计时未保存" : ""))
    }

    // MARK: paging (all of these leave the running timer — the UI confirms first via `leaveWarning`)

    /// 「第 2 组正在计时。离开会停止计时，这一次的计时不保存。」; nil when nothing is timing.
    public func leaveWarning(verb: String = "离开") -> String? {
        guard isTiming else { return nil }
        return "\(timingWhat)正在计时。\(verb)会停止计时，这一次的计时不保存。"
    }

    var timingWhat: String { "第 \(active.cursor + 1) 组" }

    /// Exit dialog body.
    public var exitMessage: String {
        "暂停训练，已填的内容都保留为草稿，还不算正式记录；回来点 Resume 继续，提交（Finish）时才保存。"
            + (isTiming ? "\n\(timingWhat)正在计时，退出会停止，这一次的计时不保存。" : "")
    }

    public mutating func stopTimer() { active.timer = nil }

    public mutating func go(to i: Int, at now: Date) {
        guard active.workoutIds.indices.contains(i) else { return }
        active.timer = nil
        active.index = i
        active.cursor = initialCursor(i)
        active.restUntil = nil
    }

    /// Back on a page: the first unfinished set / segment.
    func initialCursor(_ i: Int) -> Int {
        let id = active.workoutIds[i]
        switch active.drafts[id]?.first {
        case .timed(_, let s)?: return s.firstIndex { !$0.done } ?? 0
        default: return 0
        }
    }

    /// Another set tab on a timed page (leaves the running timer).
    public mutating func pickSet(_ k: Int) {
        guard k != active.cursor else { return }
        active.timer = nil; active.cursor = k
    }

    // MARK: strength

    private mutating func updateStrength(_ ri: Int, _ j: Int, _ f: (inout StrengthSetDraft) -> Void) {
        guard var r = active.drafts[workoutId], ri < r.count, case .strength(let id, var sets) = r[ri], j < sets.count else { return }
        f(&sets[j]); r[ri] = .strength(exerciseId: id, sets: sets); active.drafts[workoutId] = r
    }

    public mutating func setWeight(record ri: Int, set j: Int, kg: Double?) { updateStrength(ri, j) { $0.weightKg = kg } }
    public mutating func setReps(record ri: Int, set j: Int, reps: Int?) { updateStrength(ri, j) { $0.reps = reps } }
    public mutating func setRIR(record ri: Int, set j: Int, rir: Int?) { updateStrength(ri, j) { $0.rir = rir } }

    /// ✓ / un-✓. Returns 「请先填写重量」 when 重量待定 and the box is still empty.
    public mutating func toggleSet(record ri: Int, set j: Int, at now: Date) -> String? {
        let sets = strengthSets(workout: workoutId, record: ri)
        guard j < sets.count, let x = exercise(record: ri), case .setsReps(let setting) = x.setting else { return nil }
        let set = sets[j]
        if !set.done && (set.weightKg ?? 0) <= 0 && setting.bodyweight != true { return "请先填写重量" }
        if set.done {
            updateStrength(ri, j) { $0.done = false; $0.doneAt = nil; $0.restSec = nil }
            return nil
        }
        let ss = superset
        let pool = ss != nil ? records.indices.flatMap { k in strengthSets(workout: workoutId, record: k).enumerated()
            .filter { !(k == ri && $0.offset == j) }.map(\.element) }
            : sets.enumerated().filter { $0.offset != j }.map(\.element)
        let prev = pool.filter(\.done).compactMap(\.doneAt).max()
        updateStrength(ri, j) { $0.done = true; $0.doneAt = now; $0.restSec = prev.map { now.timeIntervalSince($0).rounded() } ?? 0 }
        let rest = ss.map { ri == records.count - 1 ? ($0.restBetweenRoundsSec ?? 0) : 0 } ?? setting.restSec
        active.restUntil = rest > 0 ? now.addingTimeInterval(rest) : nil
        return nil
    }

    /// 「A2 第 3 轮」 in a superset, 「第 2 组」 otherwise.
    public func setLabel(record ri: Int, set j: Int) -> String {
        superset != nil ? "A\(ri + 1) 第 \(j + 1) 轮" : "第 \(j + 1) 组"
    }

    /// Rest bar: suggestion range; the countdown uses the upper end.
    public var restSuggestion: RestSuggestion {
        if let ss = superset { return RestSuggestion(minSec: ss.restBetweenRoundsSecMin, sec: ss.restBetweenRoundsSec ?? 0) }
        switch exercise(record: 0)?.setting {
        case .setsReps(let s)?: return RestSuggestion(minSec: nil, sec: s.restSec)
        case .timed(let s)?: return RestSuggestion(minSec: nil, sec: s.restSec ?? 0)
        default: return RestSuggestion(minSec: nil, sec: 0)
        }
    }

    /// 「↻ 1:30」 restarts the rest countdown (90 s when the plan has none); Skip clears it.
    public mutating func restartRest(at now: Date) {
        let s = restSuggestion.sec
        active.restUntil = now.addingTimeInterval(s > 0 ? s : 90)
    }

    public mutating func skipRest() { active.restUntil = nil }

    // MARK: timed

    private mutating func updateTimed(_ j: Int, _ f: (inout TimedSetDraft) -> Void) {
        guard var r = active.drafts[workoutId], case .timed(let id, var sets)? = r.first, j < sets.count else { return }
        f(&sets[j]); r[0] = .timed(exerciseId: id, sets: sets); active.drafts[workoutId] = r
    }

    public func timedTarget(set j: Int) -> Double {
        let s = timedSets(workout: workoutId)
        return j < s.count ? s[j].target : 0
    }

    /// [secondsMin, seconds] (×2 per side); without a range 5 s – 60 min.
    public func timedBounds(set j: Int) -> ClosedRange<Double> {
        guard case .timed(let s)? = exercise(record: 0)?.setting, !s.sets.isEmpty else { return 5...3600 }
        let m: Double = s.perSide == true ? 2 : 1
        let hi = s.sets[min(j, s.sets.count - 1)].seconds * m
        return s.secondsMin.map { min($0 * m, hi)...hi } ?? 5...3600
    }

    public func canAdjust(by d: Double) -> Bool {
        let t = timedTarget(set: active.cursor), b = timedBounds(set: active.cursor)
        return min(b.upperBound, max(b.lowerBound, t + d)) != t
    }

    /// −5s / +5s: only this set, only this run, within the bounds.
    public mutating func adjustTarget(by d: Double) {
        let j = active.cursor, b = timedBounds(set: j)
        updateTimed(j) { $0.target = min(b.upperBound, max(b.lowerBound, $0.target + d)) }
    }

    public mutating func setAuto(_ on: Bool) { active.auto = on }

    /// ▶ Start of a timed set. Starting also resumes a paused session clock.
    public mutating func startTimer(at now: Date) {
        if active.runningSince == nil { active.runningSince = now }
        active.timer = RunningTimer(workoutId: workoutId, mark: seconds(at: now))
        active.restUntil = nil
    }

    /// ↻ 重新计时: elapsed back to 0, target unchanged.
    public mutating func restartTimer(at now: Date) {
        guard active.timer != nil else { return }
        let mark = seconds(at: now)
        active.timer?.mark = mark; active.timer?.alerted = false; active.restUntil = nil
    }

    /// ✓ 完成这一组 (or Auto at the target). Selects the next unfinished set; does not start it or turn the page.
    @discardableResult
    public mutating func completeSet(at now: Date, auto: Bool = false) -> String? {
        let j = active.cursor
        guard isTiming, pageKind == .timed, j < timedSets(workout: workoutId).count, !timedSets(workout: workoutId)[j].done else { return nil }
        let sec = auto ? timedTarget(set: j) : max(1, (timerElapsed(at: now) ?? 0).rounded())
        updateTimed(j) { $0.seconds = sec; $0.done = true }
        active.timer = nil
        let rest = restSuggestion.sec
        active.restUntil = rest > 0 ? now.addingTimeInterval(rest) : nil
        if let next = timedSets(workout: workoutId).firstIndex(where: { !$0.done }) {
            active.cursor = next
            return "第 \(j + 1) 组完成 · \(TrainFormat.hold(sec)) · 下一组按 Start 开始"
        }
        return "这一项完成 · 可以翻到下一页"
    }

    /// 「✓ 已完成 · 撤销」
    public mutating func undoSet(_ j: Int) { updateTimed(j) { $0.done = false; $0.seconds = nil } }

    /// Ring countdown: 「00:45」, over target 「+0:10」.
    public func timerDisplay(at now: Date) -> TimerDisplay {
        let fmt = { (s: Double) in String(format: "%02d:%02d", Int(s) / 60, Int(s) % 60) }
        let left = timedTarget(set: active.cursor) - (timerElapsed(at: now) ?? 0)
        return left >= 0 ? TimerDisplay(text: fmt(left.rounded(.up)), over: false)
            : TimerDisplay(text: "+" + TrainFormat.mmss((-left).rounded(.down)), over: true)
    }

    // MARK: run (mock v4 §2: one count-up timer; entries stamped with its time)

    /// The run has been started (its timer has run at some point); before that nothing can be logged.
    public var runStarted: Bool { active.runningSince != nil || active.clock > 0 }

    /// The plan above the timer, with the segment the timer is in highlighted.
    public func runPlanView(at now: Date, format: TrainFormat) -> RunPlanView {
        RunRules.planView(runPlan, elapsed: seconds(at: now), format: format)
    }

    private mutating func updateRun(_ f: (inout RunDraft) -> Void) {
        guard var r = active.drafts[workoutId], case .run(let id, var d)? = r.first else { return }
        f(&d); r[0] = .run(exerciseId: id, log: d); active.drafts[workoutId] = r
    }

    /// Prefill of 「＋ 速度 / 坡度」: the last entry, else the target of the segment the timer is in.
    public func speedPrefill(at now: Date) -> (kmh: Double?, incline: Double?) {
        if let e = runDraft(workout: workoutId).speedLog.last { return (e.speedKmh, e.inclinePct) }
        var start = 0.0, el = seconds(at: now)
        for g in runPlan {
            if el < (start + g.minutes) * 60 { return (g.speedKmh, g.inclinePct) }
            start += g.minutes
        }
        return (runPlan.last?.speedKmh, runPlan.last?.inclinePct)
    }

    /// Prefill of 「＋ 心率」: the last entry.
    public var heartPrefill: Int? { runDraft(workout: workoutId).heartLog.last?.bpm }

    /// A speed / incline entry at `atSec` (the timer when the button was pressed); entries stay in time order.
    public mutating func logSpeed(_ kmh: Double, incline: Double?, atSec: Double) -> String? {
        guard runStarted else { return "先按 ▶ Start" }
        guard RunRules.speedKmh.contains(kmh), incline.map(RunRules.incline.contains) ?? true else { return "速度 1–25 km/h，坡度 0–15%" }
        let e = SpeedEntry(atSec: max(0, atSec.rounded(.down)), speedKmh: kmh, inclinePct: incline)
        updateRun { d in d.speedLog.insert(e, at: d.speedLog.firstIndex { $0.atSec > e.atSec } ?? d.speedLog.count) }
        return nil
    }

    public mutating func logHeart(_ bpm: Int, atSec: Double) -> String? {
        guard runStarted else { return "先按 ▶ Start" }
        guard RunRules.bpm.contains(bpm) else { return "心率需为 30–250" }
        let e = HeartEntry(atSec: max(0, atSec.rounded(.down)), bpm: bpm)
        updateRun { d in d.heartLog.insert(e, at: d.heartLog.firstIndex { $0.atSec > e.atSec } ?? d.heartLog.count) }
        return nil
    }

    /// Change an entry's values (its time stays).
    public mutating func updateSpeed(_ i: Int, kmh: Double, incline: Double?) -> String? {
        guard RunRules.speedKmh.contains(kmh), incline.map(RunRules.incline.contains) ?? true else { return "速度 1–25 km/h，坡度 0–15%" }
        updateRun { d in if d.speedLog.indices.contains(i) { d.speedLog[i].speedKmh = kmh; d.speedLog[i].inclinePct = incline } }
        return nil
    }

    public mutating func updateHeart(_ i: Int, bpm: Int) -> String? {
        guard RunRules.bpm.contains(bpm) else { return "心率需为 30–250" }
        updateRun { d in if d.heartLog.indices.contains(i) { d.heartLog[i].bpm = bpm } }
        return nil
    }

    public mutating func deleteSpeed(_ i: Int) { updateRun { d in if d.speedLog.indices.contains(i) { d.speedLog.remove(at: i) } } }
    public mutating func deleteHeart(_ i: Int) { updateRun { d in if d.heartLog.indices.contains(i) { d.heartLog.remove(at: i) } } }

    // MARK: countdown (mock v7 §4)

    public func countdownLeft(at now: Date) -> Double? {
        guard let c = active.countdown else { return nil }
        return max(0, c.leftSec - (c.runningSince.map { now.timeIntervalSince($0) } ?? 0))
    }
    public var countdownRunning: Bool { active.countdown?.runningSince != nil }

    /// 0:01–99:59; stops it and starts over from this time.
    public mutating func setCountdown(_ sec: Double) -> String? {
        guard (1...5999).contains(sec) else { return "倒计时 0:01–99:59" }
        active.countdown = Countdown(setSec: sec, leftSec: sec)
        return nil
    }
    public mutating func startCountdown(at now: Date) {
        guard var c = active.countdown, c.runningSince == nil else { return }
        if c.leftSec <= 0 { c.leftSec = c.setSec }
        c.runningSince = now; active.countdown = c
    }
    public mutating func pauseCountdown(at now: Date) {
        guard var c = active.countdown, c.runningSince != nil else { return }
        c.leftSec = countdownLeft(at: now) ?? 0; c.runningSince = nil; active.countdown = c
    }
    public mutating func resetCountdown() {
        guard var c = active.countdown else { return }
        c.leftSec = c.setSec; c.runningSince = nil; active.countdown = c
    }
    /// True once when the running countdown reaches 0 (it then stops at 0).
    public mutating func countdownFinished(at now: Date) -> Bool {
        guard var c = active.countdown, c.runningSince != nil, (countdownLeft(at: now) ?? 1) <= 0 else { return false }
        c.leftSec = 0; c.runningSince = nil; active.countdown = c
        return true
    }
    /// When a running countdown will end (for the notification in the background).
    public var countdownEnds: Date? { active.countdown.flatMap { c in c.runningSince.map { $0.addingTimeInterval(c.leftSec) } } }

    // MARK: tick

    /// Called every half second (and on returning to the App): target alerts and Auto on timed sets.
    public mutating func tick(at now: Date) -> [RuntimeEvent] {
        guard let t = active.timer, active.runningSince != nil, t.workoutId == workoutId, pageKind == .timed else { return [] }
        var events: [RuntimeEvent] = []
        let target = timedTarget(set: active.cursor)
        guard let el = timerElapsed(at: now), el >= target, !t.alerted else { return [] }
        active.timer?.alerted = true
        if active.auto {
            events.append(.targetReached(message: nil))
            if let msg = completeSet(at: now.addingTimeInterval(-(el - target)), auto: true) { events.append(.toast(msg)) }
        } else {
            events.append(.targetReached(message: "⏰ 到目标时间 · 继续计时中"))
        }
        return events
    }

    /// When the running timed set reaches its target, as a wall-clock date (for system notifications in the background).
    public func upcomingTargets(after now: Date, limit: Int = 30) -> [(date: Date, message: String)] {
        guard let t = active.timer, active.runningSince != nil, let el = timerElapsed(at: now), pageKind == .timed else { return [] }
        let left = timedTarget(set: active.cursor) - el
        guard left > 0, !t.alerted else { return [] }
        return [(now.addingTimeInterval(left), active.auto ? "第 \(active.cursor + 1) 组到时间 · 已自动完成" : "⏰ 到目标时间 · 继续计时中")]
    }
}
