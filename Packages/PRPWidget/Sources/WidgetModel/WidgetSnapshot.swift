import Foundation

/// What the App writes to the App Group and the widget reads (icons/icon_pkg/README.md §4).
/// Additions to the README's shape, all optional so its example still decodes:
/// `date` (the day it was written for), `train.muscles` / `train.done`, `finance.symbols`, and `tomorrow`
/// (tomorrow's plan and targets, shown after midnight until the App writes again — user, 2026-11-22).
/// `train` is null on a rest day.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var mood: String
    public var date: String?
    public var train: Train?
    public var diet: Diet
    public var finance: Finance
    public var tomorrow: Tomorrow?
    public var updatedAt: String

    public init(mood: String, date: String?, train: Train?, diet: Diet, finance: Finance, tomorrow: Tomorrow?, updatedAt: String) {
        self.mood = mood; self.date = date; self.train = train; self.diet = diet; self.finance = finance
        self.tomorrow = tomorrow; self.updatedAt = updatedAt
    }

    public struct Exercise: Codable, Equatable, Sendable {
        public var name: String
        public var sets: String                     // 「3 × 10 · 40 kg」
        public init(name: String, sets: String) { self.name = name; self.sets = sets }
    }

    public struct Train: Codable, Equatable, Sendable {
        public var date: String
        public var title: String
        public var type: String                     // weight / yoga / run
        public var minutes: Int?
        public var muscles: [String]?               // 「胸 · 肩 · 三头」
        public var exercises: [Exercise]
        public var deeplink: String
        public var done: Bool?
        public init(date: String, title: String, type: String, minutes: Int?, muscles: [String]?, exercises: [Exercise],
                    deeplink: String, done: Bool?) {
            self.date = date; self.title = title; self.type = type; self.minutes = minutes; self.muscles = muscles
            self.exercises = exercises; self.deeplink = deeplink; self.done = done
        }
    }

    public struct Diet: Codable, Equatable, Sendable {
        public var mealsLogged: [String]            // 餐次 ids, in the 餐次 order
        /// The widget's 「起 · 早 已记」 labels, same order as `mealsLogged` (2026-11-28; older files have none).
        public var mealsShort: [String]?
        public var kcal: Double
        public var kcalTarget: Double?
        public var protein: [Double?]               // [eaten, target]
        public var carb: [Double?]
        public var fat: [Double?]
        public var deeplink: String
        public init(mealsLogged: [String], mealsShort: [String]? = nil, kcal: Double, kcalTarget: Double?, protein: [Double?],
                    carb: [Double?], fat: [Double?], deeplink: String) {
            self.mealsLogged = mealsLogged; self.mealsShort = mealsShort; self.kcal = kcal; self.kcalTarget = kcalTarget
            self.protein = protein; self.carb = carb; self.fat = fat; self.deeplink = deeplink
        }
    }

    public struct Recent: Codable, Equatable, Sendable {
        public var tag: String                      // 餐 / 交 / 购 …
        public var name: String
        public var amount: Double                   // negative, in its own currency
        public var currency: String
        public init(tag: String, name: String, amount: Double, currency: String) {
            self.tag = tag; self.name = name; self.amount = amount; self.currency = currency
        }
    }

    public struct Finance: Codable, Equatable, Sendable {
        public var currency: String                 // 钱袋's display currency
        public var today: Double
        public var week: Double                     // Monday …
        public var recent: [Recent]
        public var symbols: [String: String]?       // code → symbol
        public init(currency: String, today: Double, week: Double, recent: [Recent], symbols: [String: String]?) {
            self.currency = currency; self.today = today; self.week = week; self.recent = recent; self.symbols = symbols
        }
    }

    public struct Tomorrow: Codable, Equatable, Sendable {
        public var date: String
        public var train: Train?
        public var kcalTarget: Double?
        public var protein: Double?
        public var carb: Double?
        public var fat: Double?
        public init(date: String, train: Train?, kcalTarget: Double?, protein: Double?, carb: Double?, fat: Double?) {
            self.date = date; self.train = train; self.kcalTarget = kcalTarget; self.protein = protein; self.carb = carb; self.fat = fat
        }
    }

    private enum K: String, CodingKey { case mood, date, train, diet, finance, tomorrow, updatedAt }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        try c.encode(mood, forKey: .mood)
        try c.encodeIfPresent(date, forKey: .date)
        try c.encode(train, forKey: .train)                 // explicit null = 今天休息
        try c.encode(diet, forKey: .diet)
        try c.encode(finance, forKey: .finance)
        try c.encodeIfPresent(tomorrow, forKey: .tomorrow)
        try c.encode(updatedAt, forKey: .updatedAt)
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }

    public static func decode(_ data: Data) throws -> WidgetSnapshot { try JSONDecoder().decode(WidgetSnapshot.self, from: data) }

    /// Same content apart from the write time.
    public func sameContent(as other: WidgetSnapshot) -> Bool {
        var a = self, b = other
        a.updatedAt = ""; b.updatedAt = ""
        return a == b
    }
}

/// The JSON file in the App Group container. The App writes, the widget only reads.
public struct SharedStore: Sendable {
    public static let appGroup = "group.com.personal.prp"
    public static let fileName = "widget.json"
    public let directory: URL?

    public init(directory: URL?) { self.directory = directory }

    public static var shared: SharedStore {
        SharedStore(directory: FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup))
    }

    var url: URL? { directory?.appendingPathComponent(Self.fileName) }

    public func read() -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? WidgetSnapshot.decode(data)
    }

    /// Writes the snapshot; returns whether its content changed (so the widget needs a reload).
    @discardableResult
    public func write(_ s: WidgetSnapshot) throws -> Bool {
        guard let dir = directory, let url else { return false }
        let changed = read().map { !$0.sameContent(as: s) } ?? true
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try s.encoded().write(to: url, options: .atomic)
        return changed
    }
}

/// prp:// links used by the widget (README §2 and §4).
public enum DeepLink: Hashable, Sendable {
    case session(String)        // prp://health/session/<id> → that session's training
    case dietToday              // prp://health/diet/today
    case train                  // prp://health/train (rest day: 「打开」)
    case finance                // prp://finance → 钱袋首页

    public var url: URL {
        switch self {
        case .session(let id): URL(string: "prp://health/session/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)")!
        case .dietToday: URL(string: "prp://health/diet/today")!
        case .train: URL(string: "prp://health/train")!
        case .finance: URL(string: "prp://finance")!
        }
    }

    public init?(url: URL) {
        guard url.scheme == "prp", let host = url.host else { return nil }
        let parts = url.path.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
        switch (host, parts) {
        case ("finance", []): self = .finance
        case ("health", ["train"]): self = .train
        case ("health", ["diet", "today"]): self = .dietToday
        case ("health", let p) where p.count == 2 && p[0] == "session" && !p[1].isEmpty: self = .session(p[1])
        default: return nil
        }
    }
}
