import Foundation
import HealthModel

// 过去的记录可以改 (docs/mocks/PRP_UI_Mock_v4_YogaRun.html §4, 2026-11-29): Mine → 训练历史 → 「编辑记录」. Any done session
// in the history range (up to 6 weeks back) can be changed: its length and feel; strength sets (kg / reps / RIR, add,
// delete); timed sets; a run's time, distance and both logs (time included). The plan, PR and the 手动修改 mark stay.
// Yoga uses its own 「记录」 dialog (YogaRules). No trace is kept (user, 2026-11-29).

/// The 「编辑记录」 page as typed. Numbers are text so a half-typed value does not jump; weights are in `weightUnit`.
public struct RecordDraft: Equatable, Sendable, Codable {
    public struct SetRow: Equatable, Sendable, Identifiable, Codable {
        public var id: String
        public var kg = ""
        public var reps = ""
        public var rir = ""
        public var seconds = ""              // timed sets
        public var restSec: Double = 0       // kept as recorded
        public init(id: String, kg: String = "", reps: String = "", rir: String = "", seconds: String = "", restSec: Double = 0) {
            self.id = id; self.kg = kg; self.reps = reps; self.rir = rir; self.seconds = seconds; self.restSec = restSec
        }
    }

    public struct LogRow: Equatable, Sendable, Identifiable, Codable {
        public var id: String
        public var time = ""                 // 「05:02」
        public var speed = ""                // speed rows, in the display unit
        public var incline = ""
        public var bpm = ""                  // heart rows
        public init(id: String, time: String = "", speed: String = "", incline: String = "", bpm: String = "") {
            self.id = id; self.time = time; self.speed = speed; self.incline = incline; self.bpm = bpm
        }
    }

    public enum Kind: String, Equatable, Sendable, Codable { case sets, timed, run }

    /// One variant of a workout (a superset has one per variant: A1, A2 …).
    public struct Part: Equatable, Sendable, Identifiable, Codable {
        public var id: String { exerciseId }
        public var exerciseId: String
        public var label: String             // 「Lat Pulldown」 / 「A1 Cable Chest Fly」
        public var kind: Kind
        public var rows: [SetRow] = []
        // run
        public var duration = ""
        public var distance = ""
        public var speedLog: [LogRow] = []
        public var heartLog: [LogRow] = []
    }

    public struct Item: Equatable, Sendable, Identifiable, Codable {
        public var id: String { workoutId }
        public var workoutId: String
        public var name: String
        public var skipReason = ""
        public var parts: [Part]
        public var isSuperset: Bool
    }

    public var sessionId: String
    public var type: CategoryType
    public var title: String
    public var minutes: String               // weight; a run's length is its timer
    public var feel: Feel?
    public var items: [Item]
    var nextRow = 0
    var originalMinutes = ""

    /// A fresh row id for added rows.
    public mutating func newRowId() -> String { nextRow += 1; return "new\(nextRow)" }
}

