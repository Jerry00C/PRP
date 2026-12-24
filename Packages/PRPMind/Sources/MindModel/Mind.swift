import Foundation

// 一念 (docs/mocks/PRP_UI_Mock_v5_Mind.html, 2026-11-29). The rules and every computed value live in the backend
// (backend/src/prp_backend/mind, GET /v1/mind/screen); these are the shapes the App shows and edits.

/// A mood to choose from. Built-in ids: calm / bright / energy / low / quiet.
public struct MindMood: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var symbol: String               // one emoji or character
    public var name: String                 // 1–6 characters
    public var order: Int
    public var hidden: Bool
    public var builtIn: Bool
    /// An own mood's colour set (one of the palettes); nil = calm. Built-in moods use their own.
    public var color: String?
    public init(id: String, symbol: String, name: String, order: Int, hidden: Bool = false, builtIn: Bool = false, color: String? = nil) {
        self.id = id; self.symbol = symbol; self.name = name; self.order = order; self.hidden = hidden; self.builtIn = builtIn
        self.color = color
    }
}

/// A mood in the 心情 ⚙ list, with the colour set it shows in.
public struct MoodItem: Decodable, Equatable, Sendable, Identifiable {
    public var mood: MindMood
    public var themeId: String
    public var id: String { mood.id }

    enum K: String, CodingKey { case themeId }
    public init(from d: Decoder) throws {
        mood = try MindMood(from: d)
        themeId = try d.container(keyedBy: K.self).decode(String.self, forKey: .themeId)
    }
}

/// Home 一念 card: 「今 21:40」「昨 16:20」「11/25」.
public struct TileRow: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var symbol: String
    public var name: String
    public var when: String
}

public struct EntryRow: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var time: String
    public var symbol: String
    public var name: String
    public var text: String?
}

/// One day on the 一念 page: 「今天」「昨天」「11月25日 周二」.
public struct DayGroup: Codable, Equatable, Sendable, Identifiable {
    public var date: String
    public var title: String
    public var rows: [EntryRow]
    public var id: String { date }
}

public struct MindPalette: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
}

public struct MindLimits: Codable, Equatable, Sendable {
    public var maxText = 2000
    public var maxMoods = 20
    public var maxName = 6
    public init() {}
}

/// Everything 一念 shows (GET /v1/mind/screen).
public struct MindScreen: Decodable, Equatable, Sendable {
    public var today: String = ""
    public var todayMoodId: String?
    public var todayThemeId: String = "calm"
    public var moods: [MoodItem] = []
    public var visibleMoods: [MindMood] = []
    public var recent: [TileRow] = []
    public var days: [DayGroup] = []
    public var hasMoreDays = false
    public var limits = MindLimits()
    public var palettes: [MindPalette] = []
    public init() {}

    public func mood(_ id: String) -> MindMood? { moods.first { $0.id == id }?.mood }
}

/// 「添加心情」 (id nil) or a record opened to change.
public struct EntryDraft: Codable, Equatable, Sendable {
    public var id: String?
    public var moodId: String?
    public var text: String
    public var at: Date
    public var timeZone: String
    public init(id: String? = nil, moodId: String? = nil, text: String = "", at: Date, timeZone: String) {
        self.id = id; self.moodId = moodId; self.text = text; self.at = at; self.timeZone = timeZone
    }
}

/// 「新心情」 (id nil) or an own mood being changed.
public struct MoodDraft: Equatable, Sendable {
    public var id: String?
    public var symbol: String
    public var name: String
    public var color: String
    public init(id: String? = nil, symbol: String, name: String, color: String = "mist") {
        self.id = id; self.symbol = symbol; self.name = name; self.color = color
    }
}
