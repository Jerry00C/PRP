import Foundation
import HealthModel

// Read-only Train page content (Spec「Train 页」). The UI only lays these out.

public enum CardStatus: String, Equatable, Sendable, Codable {
    case planned, inProgress, done, skipped
    public var label: String {
        switch self { case .planned: "Planned"; case .inProgress: "● In progress"; case .done: "✓ Done"; case .skipped: "Skipped" }
    }
}

public enum TodayAction: String, Equatable, Sendable, Codable {
    case sessions       // one row per session, each with its own button (mock v4 §3)
    case allDone        // 「✓ 全部完成」
    case importPlan     // 「Import ↑」
}

/// A Today-card row (mock v4 §3): the day's sessions can be done in any order.
public enum TodayRowAction: Equatable, Sendable, Codable {
    case start
    case resume
    case record                 // yoga: 「记录」
    case wait(String)           // 「等 S2 结束」: another training is in progress
    case done                   // ✓

    /// JSON: `{"kind": "start" | "resume" | "record" | "done"}` or `{"kind": "wait", "text": …}`.
    private enum K: String, CodingKey { case kind, text }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        switch self {
        case .start: try c.encode("start", forKey: .kind)
        case .resume: try c.encode("resume", forKey: .kind)
        case .record: try c.encode("record", forKey: .kind)
        case .done: try c.encode("done", forKey: .kind)
        case .wait(let t): try c.encode("wait", forKey: .kind); try c.encode(t, forKey: .text)
        }
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "resume": self = .resume
        case "record": self = .record
        case "done": self = .done
        case "wait": self = .wait(try c.decode(String.self, forKey: .text))
        default: self = .start
        }
    }
}

public struct TodayRow: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var label: String
    public var action: TodayRowAction
    public init(id: String, label: String, action: TodayRowAction) { self.id = id; self.label = label; self.action = action }
}

public struct TodayCard: Equatable, Sendable, Codable {
    public var dateLabel: String
    public var typeTags: String?
    public var heading: String
    public var line: String
    public var action: TodayAction
    public var next: String?
    public var complete: Bool
    public var rows: [TodayRow] = []
}

public enum SessionButton: String, Equatable, Sendable, Codable { case start, resume }

public struct SupersetRow: Equatable, Sendable, Codable {
    public var tag: String
    public var title: String
    public var detail: String
    public init(tag: String, title: String, detail: String) { self.tag = tag; self.title = title; self.detail = detail }
}

public struct WorkoutCard: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var tag: String
    public var title: String
    public var variant: String?
    public var setting: String?
    public var segments: [String] = []
    public var supersetRows: [SupersetRow] = []
    public var supersetFooter: String?
    public var status: CardStatus
    public var actual: String?
    public var reason: String?
}

public struct SessionCard: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var tag: String
    public var title: String
    public var info: String
    public var status: CardStatus
    public var button: SessionButton?
    public var workouts: [WorkoutCard]
    /// 「编辑」 shows on sessions not started yet (mock v3 §2); 「✎ 手动修改过」 after an in-app change.
    public var editable = false
    public var edited = false
    /// 「S2 进行中」 when another training is in progress and this one cannot start now (mock v4 §3).
    public var waiting: String?
    /// Yoga (mock v4 §1): the video line, the record (「✓ 完成 · 轻松」) and note, and whether 「记录」 / 「改记录」 shows.
    /// nil on a yoga card = 没有视频 (2026-11-29 A).
    public var video: VideoLine?
    public var yoga = false
    public var record: String?
    public var note: String?
    public var canRecord = false
}

public struct VideoLine: Equatable, Sendable, Codable {
    public var title: String
    public var detail: String          // 「YouTube · 45 min」
    public var url: String
    public init(title: String, detail: String, url: String) { self.title = title; self.detail = detail; self.url = url }
}

public struct DayHeader: Equatable, Sendable, Codable {
    public var title: String
    public var summary: String
    public init(title: String, summary: String) { self.title = title; self.summary = summary }
}

public struct DayCell: Equatable, Sendable, Identifiable, Codable {
    public var id: String { date }
    public var date: String
    public var weekday: String
    public var day: String
    public var label: String
    public var progress: String?
    public var complete: Bool
    public var enabled: Bool
    public var selected: Bool
}

