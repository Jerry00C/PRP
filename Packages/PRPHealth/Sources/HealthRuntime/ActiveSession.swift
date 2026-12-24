import Foundation
import HealthModel
import HealthDomain

// The in-progress training (Spec 本地状态 `active`; not exported). Everything typed during training is a draft;
// only Finish → Save writes records. Persisted after every action so the App can resume after being killed.

public struct StrengthSetDraft: Codable, Equatable, Sendable {
    public var weightKg: Double?      // nil = empty box (重量待定)
    public var reps: Int?
    public var rir: Int?
    public var done = false           // ✓
    public var doneAt: Date?
    public var restSec: Double?       // interval since the previous ticked set
    public init(weightKg: Double?, reps: Int?, rir: Int?, done: Bool = false, doneAt: Date? = nil, restSec: Double? = nil) {
        self.weightKg = weightKg; self.reps = reps; self.rir = rir; self.done = done; self.doneAt = doneAt; self.restSec = restSec
    }
}

public struct TimedSetDraft: Codable, Equatable, Sendable {
    public var target: Double         // seconds; −5s / +5s only change this run
    public var seconds: Double?
    public var done: Bool
    public init(target: Double, seconds: Double?, done: Bool) { self.target = target; self.seconds = seconds; self.done = done }
}

/// A run's entries so far (mock v4 §2): speed / incline and heart rate, each at the run timer's time, in time order.
public struct RunDraft: Codable, Equatable, Sendable {
    public var speedLog: [SpeedEntry] = []
    public var heartLog: [HeartEntry] = []
    public init(speedLog: [SpeedEntry] = [], heartLog: [HeartEntry] = []) { self.speedLog = speedLog; self.heartLog = heartLog }
}

public enum DraftRecord: Codable, Equatable, Sendable {
    case strength(exerciseId: String, sets: [StrengthSetDraft])
    case timed(exerciseId: String, sets: [TimedSetDraft])
    case run(exerciseId: String, log: RunDraft)

    public var exerciseId: String {
        switch self { case .strength(let id, _), .timed(let id, _), .run(let id, _): id }
    }
}

/// The one running timed-set timer. Measured on the session clock, so pausing the session pauses it too.
public struct RunningTimer: Codable, Equatable, Sendable {
    public var workoutId: String
    public var mark: Double           // session seconds when this set / segment started
    public var alerted = false        // target reached already signalled
}

/// Values entered in the Finish dialog.
public struct FinishInput: Codable, Equatable, Sendable {
    public var skipReasons: [String: String] = [:]
    public var feel: Feel?
    /// Run: the distance typed at the end (optional, by workout id).
    public var distanceKm: [String: Double] = [:]
    /// Run: each entry's time range typed at the end (mock v7 §4); none = until the next entry.
    public var runRanges: [String: RunRanges] = [:]

    public init() {}

    public static let quickReasons = ["No time", "Fatigue", "Pain / injury", "Equipment busy", "Swapped exercise"]
    public static let maxReason = 200


    public mutating func setReason(_ text: String, for workoutId: String) {
        skipReasons[workoutId] = String(text.prefix(Self.maxReason))
    }

    /// Tap fills the quick reason; tapping the same one again clears it.
    public mutating func toggleQuickReason(_ r: String, for workoutId: String) {
        skipReasons[workoutId] = skipReasons[workoutId] == r ? "" : r
    }
}

/// 倒计时: the time set, what is left when paused, running since.
public struct Countdown: Codable, Equatable, Sendable {
    public var setSec: Double
    public var leftSec: Double
    public var runningSince: Date?
    public init(setSec: Double, leftSec: Double, runningSince: Date? = nil) { self.setSec = setSec; self.leftSec = leftSec; self.runningSince = runningSince }
}

public struct ActiveSession: Codable, Equatable, Sendable {
    public var sessionId: String
    public var workoutIds: [String]
    public var index: Int                         // current page
    public var cursor: Int                        // current set on a timed page
    public var clock: Double                      // session seconds accumulated before `runningSince` (a run's timer)
    public var runningSince: Date?                // nil = session clock paused
    public var drafts: [String: [DraftRecord]]
    public var timer: RunningTimer?
    public var restUntil: Date?
    public var auto = true                        // Auto: on for every training, not remembered
    public var hiddenAt: Date?                    // App went to the background
    public var heartbeat: Date?
    public var finishInput = FinishInput()
    /// The run page's countdown (mock v7 §4); not saved into the record.
    public var countdown: Countdown?

    public init(sessionId: String, workoutIds: [String], index: Int, cursor: Int, clock: Double, runningSince: Date?,
                drafts: [String: [DraftRecord]]) {
        self.sessionId = sessionId; self.workoutIds = workoutIds; self.index = index; self.cursor = cursor
        self.clock = clock; self.runningSince = runningSince; self.drafts = drafts
    }
}
