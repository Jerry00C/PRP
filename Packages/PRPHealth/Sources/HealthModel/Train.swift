import Foundation

// Train schema — mirrors "Train schema" in docs/health/health-schema-spec.md.
// Property names equal the JSON keys of prp_library / prp_plan / prp_records (schemaVersion 5).

public enum CategoryType: String, Codable, Sendable, CaseIterable {
    case weight, yoga, run
}

public enum Video: Equatable, Sendable {
    case youtube(videoId: String, url: String)
    case url(String)
    case file(storageKey: String, fileName: String, bytes: Int)
}

extension Video: Codable {
    private enum K: String, CodingKey { case type, videoId, url, storageKey, fileName, bytes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        switch try c.decode(String.self, forKey: .type) {
        case "youtube":
            let url = try c.decode(String.self, forKey: .url)
            guard let id = try c.decodeIfPresent(String.self, forKey: .videoId) ?? YouTube.videoId(from: url) else {
                throw DecodingError.dataCorruptedError(forKey: .url, in: c, debugDescription: "not a YouTube url")
            }
            self = .youtube(videoId: id, url: url)
        case "url":
            let url = try c.decode(String.self, forKey: .url)
            guard YouTube.isHTTPURL(url) else {
                throw DecodingError.dataCorruptedError(forKey: .url, in: c, debugDescription: "not an http(s) url")
            }
            self = .url(url)
        case "file":
            self = .file(storageKey: try c.decode(String.self, forKey: .storageKey),
                         fileName: try c.decode(String.self, forKey: .fileName),
                         bytes: try c.decode(Int.self, forKey: .bytes))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown video type")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        switch self {
        case let .youtube(id, url):
            try c.encode("youtube", forKey: .type); try c.encode(id, forKey: .videoId); try c.encode(url, forKey: .url)
        case let .url(url):
            try c.encode("url", forKey: .type); try c.encode(url, forKey: .url)
        case let .file(key, name, bytes):
            try c.encode("file", forKey: .type); try c.encode(key, forKey: .storageKey)
            try c.encode(name, forKey: .fileName); try c.encode(bytes, forKey: .bytes)
        }
    }
}

public enum YouTube {
    public static func isHTTPURL(_ s: String) -> Bool {
        s.range(of: #"^https?://\S+$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Extracts the 11-character id from youtube.com/watch?v=, youtu.be/, /shorts/, /embed/ links.
    public static func videoId(from url: String) -> String? {
        guard isHTTPURL(url) else { return nil }
        let patterns = [#"youtu\.be/([A-Za-z0-9_-]{11})"#, #"[?&]v=([A-Za-z0-9_-]{11})"#,
                        #"youtube\.com/(?:shorts|embed|live)/([A-Za-z0-9_-]{11})"#]
        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p),
                  let m = re.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)),
                  let r = Range(m.range(at: 1), in: url) else { continue }
            return String(url[r])
        }
        return nil
    }
}

public struct ExerciseCategory: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var type: CategoryType
    public var targetMuscle: [String]
    public var cue: String?
    public var video: Video?
    public var prKg: Double?

    public init(id: String, name: String, type: CategoryType, targetMuscle: [String], cue: String? = nil,
                video: Video? = nil, prKg: Double? = nil) {
        self.id = id; self.name = name; self.type = type; self.targetMuscle = targetMuscle
        self.cue = cue; self.video = video; self.prKg = prKg
    }
}

public struct SetsRepsSetting: Codable, Equatable, Sendable {
    public var sets: Int
    public var reps: Int
    public var repsMax: Int?
    public var perSide: Bool?
    public var weightKg: Double
    public var bodyweight: Bool?
    public var rir: Int?
    public var rirMin: Int?
    public var restSec: Double
    public var isPrTest: Bool?

    public init(sets: Int, reps: Int, repsMax: Int? = nil, perSide: Bool? = nil, weightKg: Double,
                bodyweight: Bool? = nil, rir: Int?, rirMin: Int? = nil, restSec: Double, isPrTest: Bool? = nil) {
        self.sets = sets; self.reps = reps; self.repsMax = repsMax; self.perSide = perSide
        self.weightKg = weightKg; self.bodyweight = bodyweight; self.rir = rir; self.rirMin = rirMin
        self.restSec = restSec; self.isPrTest = isPrTest
    }
}

public struct TimedSet: Codable, Equatable, Sendable {
    public var seconds: Double
    public init(seconds: Double) { self.seconds = seconds }
}

public struct TimedSetting: Codable, Equatable, Sendable {
    public var sets: [TimedSet]
    public var secondsMin: Double?
    public var perSide: Bool?
    public var restSec: Double?

    public init(sets: [TimedSet], secondsMin: Double? = nil, perSide: Bool? = nil, restSec: Double? = nil) {
        self.sets = sets; self.secondsMin = secondsMin; self.perSide = perSide; self.restSec = restSec
    }
}

/// One treadmill segment of a run plan (2026-11-29): minutes, target speed (km/h) and incline, all optional but minutes.
public struct RunSegment: Codable, Equatable, Sendable {
    public var name: String
    public var minutes: Double
    public var minutesMax: Double?
    /// Target speed in km/h, 1–25; nil = 速度待定.
    public var speedKmh: Double?
    /// Target incline in %, 0–15.
    public var inclinePct: Double?
    public var note: String?

    public init(name: String, minutes: Double, minutesMax: Double? = nil, speedKmh: Double? = nil, inclinePct: Double? = nil,
                note: String? = nil) {
        self.name = name; self.minutes = minutes; self.minutesMax = minutesMax
        self.speedKmh = speedKmh; self.inclinePct = inclinePct; self.note = note
    }
}

public struct RunSetting: Codable, Equatable, Sendable {
    public var segments: [RunSegment]
    public init(segments: [RunSegment]) { self.segments = segments }
}

public enum Setting: Equatable, Sendable {
    case setsReps(SetsRepsSetting)
    case timed(TimedSetting)
    case run(RunSetting)

    public var kind: String {
        switch self { case .setsReps: "setsReps"; case .timed: "timed"; case .run: "run" }
    }
}

extension Setting: Codable {
    private enum K: String, CodingKey { case type }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        switch try c.decode(String.self, forKey: .type) {
        case "setsReps": self = .setsReps(try SetsRepsSetting(from: decoder))
        case "timed": self = .timed(try TimedSetting(from: decoder))
        case "run": self = .run(try RunSetting(from: decoder))
        default: throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown setting type")
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .setsReps(let s): try s.encode(to: encoder)
        case .timed(let s): try s.encode(to: encoder)
        case .run(let s): try s.encode(to: encoder)
        }
        var c = encoder.container(keyedBy: K.self)
        try c.encode(kind, forKey: .type)
    }
}

public struct Exercise: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var categoryId: String
    public var name: String
    public var setting: Setting

    public init(id: String, categoryId: String, name: String, setting: Setting) {
        self.id = id; self.categoryId = categoryId; self.name = name; self.setting = setting
    }
}

public struct SupersetExercise: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var exerciseIds: [String]
    public var rounds: Int
    public var restBetweenRoundsSec: Double?
    public var restBetweenRoundsSecMin: Double?

    public init(id: String, name: String, exerciseIds: [String], rounds: Int,
                restBetweenRoundsSec: Double? = nil, restBetweenRoundsSecMin: Double? = nil) {
        self.id = id; self.name = name; self.exerciseIds = exerciseIds; self.rounds = rounds
        self.restBetweenRoundsSec = restBetweenRoundsSec; self.restBetweenRoundsSecMin = restBetweenRoundsSecMin
    }
}

public enum SessionStatus: String, Codable, Sendable { case planned, inProgress, done }
public enum Feel: String, Codable, Sendable { case easy, steady, hard }

/// The YouTube video of a yoga session (2026-11-29): title and length are typed by hand; the App only opens the link.
public struct SessionVideo: Codable, Equatable, Sendable {
    public var url: String
    public var title: String
    public var durationMin: Int
    public init(url: String, title: String, durationMin: Int) { self.url = url; self.title = title; self.durationMin = durationMin }
}

/// Spec: TrainingSession = base & ({type:'weight'} | {type:'yoga', video, completed?, note?} | {type:'run'}).
/// Stored flat; `video` / `completed` / `note` are only set when `type == .yoga` (enforced by domain rules).
public struct TrainingSession: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var date: String
    public var order: Int
    public var type: CategoryType
    public var title: String?
    public var plannedStart: String?
    public var plannedMin: Int?
    public var plannedMinMax: Int?
    public var status: SessionStatus
    public var startedAt: String?
    public var finishedAt: String?
    public var activeSec: Double?
    public var feel: Feel?
    /// Created or changed in the App (mock v3 §2 「✎ 手动修改过」; the import preview names these dates).
    public var editedManually: Bool?
    /// Yoga only: the video to follow.
    public var video: SessionVideo?
    /// Yoga only, once recorded: 完成 / 没做完.
    public var completed: Bool?
    /// Yoga only: free text, ≤ 500 characters.
    public var note: String?

    public init(id: String, date: String, order: Int, type: CategoryType, title: String? = nil,
                plannedStart: String? = nil, plannedMin: Int? = nil, plannedMinMax: Int? = nil,
                status: SessionStatus = .planned, startedAt: String? = nil, finishedAt: String? = nil,
                activeSec: Double? = nil, feel: Feel? = nil, editedManually: Bool? = nil,
                video: SessionVideo? = nil, completed: Bool? = nil, note: String? = nil) {
        self.id = id; self.date = date; self.order = order; self.type = type; self.title = title
        self.plannedStart = plannedStart; self.plannedMin = plannedMin; self.plannedMinMax = plannedMinMax
        self.status = status; self.startedAt = startedAt; self.finishedAt = finishedAt; self.activeSec = activeSec
        self.feel = feel; self.editedManually = editedManually; self.video = video; self.completed = completed; self.note = note
    }
}

public enum WorkoutStatus: String, Codable, Sendable { case planned, done, skipped }

public struct Workout: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var sessionId: String
    public var order: Int
    public var exerciseId: String?
    public var supersetExerciseId: String?
    public var status: WorkoutStatus
    public var skipReason: String?
    public var actual: [ActualRecord]?

    public init(id: String, sessionId: String, order: Int, exerciseId: String? = nil, supersetExerciseId: String? = nil,
                status: WorkoutStatus = .planned, skipReason: String? = nil, actual: [ActualRecord]? = nil) {
        self.id = id; self.sessionId = sessionId; self.order = order; self.exerciseId = exerciseId
        self.supersetExerciseId = supersetExerciseId; self.status = status; self.skipReason = skipReason
        self.actual = actual
    }
}

public struct ActualSet: Codable, Equatable, Sendable {
    public var setIndex: Int
    public var weightKg: Double
    public var reps: Int
    public var rir: Int?
    public var restSec: Double
    public init(setIndex: Int, weightKg: Double, reps: Int, rir: Int? = nil, restSec: Double) {
        self.setIndex = setIndex; self.weightKg = weightKg; self.reps = reps; self.rir = rir; self.restSec = restSec
    }
}

public struct ActualTimedSet: Codable, Equatable, Sendable {
    public var setIndex: Int
    public var seconds: Double
    public init(setIndex: Int, seconds: Double) { self.setIndex = setIndex; self.seconds = seconds }
}

/// A speed / incline entry made during a run, at `atSec` on the run timer (2026-11-29).
public struct SpeedEntry: Codable, Equatable, Sendable {
    public var atSec: Double
    public var speedKmh: Double
    public var inclinePct: Double?
    /// The time range this entry held, filled at Finish (mock v7 §4, 2026-12-06); older records have none.
    public var fromSec: Double?
    public var toSec: Double?
    public init(atSec: Double, speedKmh: Double, inclinePct: Double? = nil, fromSec: Double? = nil, toSec: Double? = nil) {
        self.atSec = atSec; self.speedKmh = speedKmh; self.inclinePct = inclinePct; self.fromSec = fromSec; self.toSec = toSec
    }
}

/// A heart-rate entry made during a run, at `atSec` on the run timer.
public struct HeartEntry: Codable, Equatable, Sendable {
    public var atSec: Double
    public var bpm: Int
    public var fromSec: Double?
    public var toSec: Double?
    public init(atSec: Double, bpm: Int, fromSec: Double? = nil, toSec: Double? = nil) {
        self.atSec = atSec; self.bpm = bpm; self.fromSec = fromSec; self.toSec = toSec
    }
}

/// What a run records: the timer's total, the distance typed at the end, and the two logs in time order.
public struct RunRecord: Equatable, Sendable {
    public var durationSec: Double
    public var distanceKm: Double?
    public var speedLog: [SpeedEntry]
    public var heartLog: [HeartEntry]
    public init(durationSec: Double, distanceKm: Double? = nil, speedLog: [SpeedEntry] = [], heartLog: [HeartEntry] = []) {
        self.durationSec = durationSec; self.distanceKm = distanceKm; self.speedLog = speedLog; self.heartLog = heartLog
    }
}

/// Speed display unit; values are stored in km/h.
public enum RunDisplayUnit: String, Codable, Sendable, CaseIterable {
    case kmh = "km/h", mph
}

public enum ActualRecord: Equatable, Sendable {
    case setsReps(exerciseId: String, sets: [ActualSet])
    case timed(exerciseId: String, sets: [ActualTimedSet])
    case run(exerciseId: String, RunRecord)

    public var exerciseId: String {
        switch self { case .setsReps(let id, _), .timed(let id, _), .run(let id, _): id }
    }
}

extension ActualRecord: Codable {
    private enum K: String, CodingKey { case exerciseId, type, sets, durationSec, distanceKm, speedLog, heartLog }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        let id = try c.decode(String.self, forKey: .exerciseId)
        switch try c.decode(String.self, forKey: .type) {
        case "setsReps": self = .setsReps(exerciseId: id, sets: try c.decode([ActualSet].self, forKey: .sets))
        case "timed": self = .timed(exerciseId: id, sets: try c.decode([ActualTimedSet].self, forKey: .sets))
        case "run":
            self = .run(exerciseId: id, RunRecord(durationSec: try c.decode(Double.self, forKey: .durationSec),
                                                  distanceKm: try c.decodeIfPresent(Double.self, forKey: .distanceKm),
                                                  speedLog: try c.decodeIfPresent([SpeedEntry].self, forKey: .speedLog) ?? [],
                                                  heartLog: try c.decodeIfPresent([HeartEntry].self, forKey: .heartLog) ?? []))
        default: throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown actual type")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        try c.encode(exerciseId, forKey: .exerciseId)
        switch self {
        case let .setsReps(_, sets): try c.encode("setsReps", forKey: .type); try c.encode(sets, forKey: .sets)
        case let .timed(_, sets): try c.encode("timed", forKey: .type); try c.encode(sets, forKey: .sets)
        case let .run(_, r):
            try c.encode("run", forKey: .type); try c.encode(r.durationSec, forKey: .durationSec)
            try c.encodeIfPresent(r.distanceKm, forKey: .distanceKm)
            try c.encode(r.speedLog, forKey: .speedLog); try c.encode(r.heartLog, forKey: .heartLog)
        }
    }
}
