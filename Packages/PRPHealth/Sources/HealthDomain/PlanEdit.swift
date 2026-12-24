import Foundation
import HealthModel

// 训练计划：新建 / 编辑 / 删除 (docs/mocks/PRP_UI_Mock_v3_Edit.html §2, 2026-11-28). Only sessions that have not started
// (planned) can be changed; every workout of a session has the session's type.

/// The 「编辑训练」 page as typed.
public struct SessionDraft: Equatable, Sendable, Codable {
    public struct Item: Equatable, Sendable, Identifiable, Codable {
        public var id: String                 // the workout id, or a temporary one for a new item
        public var exerciseId: String?
        public var supersetId: String?
        public init(id: String, exerciseId: String?, supersetId: String?) { self.id = id; self.exerciseId = exerciseId; self.supersetId = supersetId }
    }

    public var id: String?                    // nil = new session
    public var date: String
    public var type: CategoryType
    public var title: String
    public var plannedStart: String           // "" = none, else HH:MM
    public var plannedMin: String             // "" = none
    public var items: [Item]
    /// Yoga (mock v4 §1): the video instead of items; the planned length is the video's. All empty = no video.
    public var videoURL = ""
    public var videoTitle = ""
    public var videoMinutes = ""

    public init(id: String? = nil, date: String, type: CategoryType, title: String, plannedStart: String, plannedMin: String, items: [Item],
                videoURL: String = "", videoTitle: String = "", videoMinutes: String = "") {
        self.id = id; self.date = date; self.type = type; self.title = title; self.plannedStart = plannedStart
        self.plannedMin = plannedMin; self.items = items
        self.videoURL = videoURL; self.videoTitle = videoTitle; self.videoMinutes = videoMinutes
    }
}

extension SessionDraft {
    /// Any of the three video fields typed; all empty = 不放视频 (2026-11-29 A).
    public var hasVideo: Bool {
        [videoURL, videoTitle, videoMinutes].contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
    /// 「用过的视频」 (2026-11-29 B).
    public mutating func use(_ v: SessionVideo) { videoURL = v.url; videoTitle = v.title; videoMinutes = "\(v.durationMin)" }
    /// 「不放视频」.
    public mutating func clearVideo() { videoURL = ""; videoTitle = ""; videoMinutes = "" }
}

public struct PlanSaveResult: Equatable, Sendable {
    public var changes: HealthChanges
    public var sessionId: String
}

/// 「调整」 fields of a variant.
public enum AdjustForm: Equatable, Sendable {
    public struct RunRow: Equatable, Sendable, Codable {
        public var name: String
        public var minutes: String
        public var speed: String              // in the display unit; "" = 速度待定
        public var incline: String            // % ; "" = none
        public init(name: String, minutes: String, speed: String, incline: String) {
            self.name = name; self.minutes = minutes; self.speed = speed; self.incline = incline
        }
    }
    case setsReps(SetsRepsForm)
    case timed(durations: String, restSec: Double?)
    case run([RunRow])
}

/// 「添加动作」: variants of the session's type, by exercise, and supersets.
public struct PlanPicker: Equatable, Sendable, Codable {
    public struct Variant: Equatable, Sendable, Identifiable, Codable { public var id: String; public var name: String; public var detail: String }
    public struct Category: Equatable, Sendable, Identifiable, Codable { public var id: String; public var name: String; public var variants: [Variant] }
    public struct Superset: Equatable, Sendable, Identifiable, Codable { public var id: String; public var name: String; public var detail: String }
    public var categories: [Category]
    public var supersets: [Superset]
}


