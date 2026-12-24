import Foundation

enum PRPError: Error, LocalizedError, Equatable {
    case invalid(String), database(String), conflict(String)
    var errorDescription: String? {
        switch self { case .invalid(let s), .database(let s), .conflict(let s): return s }
    }
}
struct EntityID<Tag>: Hashable, Codable, Sendable {
    let rawValue: UUID
    init(_ value: UUID = UUID()) { rawValue = value }
}
enum ProfileTag {}
typealias ProfileID = EntityID<ProfileTag>
protocol AppClock: Sendable { var now: Date { get } }
struct SystemClock: AppClock { var now: Date { Date() } }
struct FixedClock: AppClock { let now: Date }
protocol IDGenerator: Sendable { func next() -> UUID }
struct UUIDGenerator: IDGenerator { func next() -> UUID { UUID() } }

enum MassUnit: String, Codable, CaseIterable, Sendable { case kg, lb }
struct Mass: Equatable, Codable, Sendable {
    let milligrams: Int64
    static let poundsPerKilogram = Decimal(string: "2.20462262185")!
    init(milligrams: Int64) throws {
        guard milligrams >= 0 else { throw PRPError.invalid("Weight must be nonnegative") }
        self.milligrams = milligrams
    }
    init(value: Decimal, unit: MassUnit) throws {
        guard !value.isNaN, value >= 0, value <= 1_000_000 else { throw PRPError.invalid("Invalid weight") }
        var scaled = (unit == .kg ? value : value / Self.poundsPerKilogram) * 1_000_000
        var rounded = Decimal(); NSDecimalRound(&rounded, &scaled, 0, .plain)
        try self.init(milligrams: NSDecimalNumber(decimal: rounded).int64Value)
    }
    private enum CodingKeys: String, CodingKey { case milligrams }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(milligrams: c.decode(Int64.self, forKey: .milligrams))
    }
    func value(in unit: MassUnit) -> Decimal {
        let kg = Decimal(milligrams) / 1_000_000
        return unit == .kg ? kg : kg * Self.poundsPerKilogram
    }
    func display(in unit: MassUnit) -> String {
        var value = value(in: unit), rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        return NSDecimalNumber(decimal: rounded).stringValue
    }
}
enum FoodUnit: String, Codable, Sendable { case g, ml, piece }
enum FoodState: String, Codable, Sendable { case raw, cooked, readyToEat }
struct FoodQuantity: Equatable, Codable, Sendable {
    let milli: Int64
    let unit: FoodUnit
    init(milli: Int64, unit: FoodUnit) throws {
        guard milli >= 0, milli <= 1_000_000_000 else { throw PRPError.invalid("Invalid food quantity") }
        self.milli = milli; self.unit = unit
    }
    private enum CodingKeys: String, CodingKey { case milli, unit }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(milli: c.decode(Int64.self, forKey: .milli), unit: c.decode(FoodUnit.self, forKey: .unit))
    }
}
struct Nutrition: Equatable, Codable, Sendable {
    var kcal: Decimal?
    var protein: Decimal?
    var carbs: Decimal?
    var fat: Decimal?
    static let zero = Nutrition(kcal: 0, protein: 0, carbs: 0, fat: 0)
    static func + (lhs: Self, rhs: Self) -> Self { combine(lhs, rhs, +) }
    static func - (lhs: Self, rhs: Self) -> Self { combine(lhs, rhs, -) }
    private static func combine(_ a: Self, _ b: Self, _ op: (Decimal, Decimal) -> Decimal) -> Self {
        func f(_ x: Decimal?, _ y: Decimal?) -> Decimal? { guard let x, let y else { return nil }; return op(x,y) }
        return .init(kcal: f(a.kcal,b.kcal), protein: f(a.protein,b.protein), carbs: f(a.carbs,b.carbs), fat: f(a.fat,b.fat))
    }
    func scaled(quantity: FoodQuantity, basis: FoodQuantity) throws -> Self {
        guard basis.milli > 0, basis.unit == quantity.unit else { throw PRPError.invalid("Incompatible nutrient basis") }
        let factor = Decimal(quantity.milli) / Decimal(basis.milli)
        return .init(kcal: kcal.map { $0 * factor }, protein: protein.map { $0 * factor }, carbs: carbs.map { $0 * factor }, fat: fat.map { $0 * factor })
    }
}
struct LocalDate: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    let rawValue: String
    var description: String { rawValue }
    init(_ raw: String) throws {
        let f = Self.formatter(TimeZone(secondsFromGMT: 0)!)
        guard raw.count == 10, let d = f.date(from: raw), f.string(from: d) == raw else { throw PRPError.invalid("Invalid calendar date: \(raw)") }
        rawValue = raw
    }
    init(_ date: Date, timezone: TimeZone) { rawValue = Self.formatter(timezone).string(from: date) }
    static func formatter(_ timezone: TimeZone) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timezone; f.dateFormat = "yyyy-MM-dd"; f.isLenient = false; return f
    }
    var date: Date { Self.formatter(TimeZone(secondsFromGMT: 0)!).date(from: rawValue)! }
    func adding(days: Int) -> Self { Self(date.addingTimeInterval(Double(days) * 86400), timezone: TimeZone(secondsFromGMT: 0)!) }
    func days(since other: Self) -> Int { Int(date.timeIntervalSince(other.date) / 86400) }
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    init(from decoder: Decoder) throws { try self.init(decoder.singleValueContainer().decode(String.self)) }
    func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(rawValue) }
}
extension Nutrition {
    enum CodingKeys:String,CodingKey{case kcal,protein,carbs,fat}
    func encode(to encoder:Encoder)throws{var c=encoder.container(keyedBy:CodingKeys.self);try c.encode(kcal,forKey:.kcal);try c.encode(protein,forKey:.protein);try c.encode(carbs,forKey:.carbs);try c.encode(fat,forKey:.fat)}
}
