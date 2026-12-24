import Foundation
struct HomeRepository: Sendable {
    let database: DatabaseStore
    let profile: ProfileID
    let clock: any AppClock
    let timezone: TimeZone
    var today: LocalDate { LocalDate(clock.now, timezone: timezone) }
    func saveMood(_ mood: Mood) async throws {
        let date = today.rawValue, now = Int64(clock.now.timeIntervalSince1970*1000), zone = timezone.identifier
        try await database.transaction { c in try c.execute("INSERT INTO mood_entries(profile_id,local_date,timezone,mood,created_at,updated_at) VALUES(?,?,?,?,?,?) ON CONFLICT(profile_id,local_date) DO UPDATE SET mood=excluded.mood, updated_at=excluded.updated_at", [.text(profile.rawValue.uuidString),.text(date),.text(zone),.text(mood.rawValue),.integer(now),.integer(now)]) }
    }
    func mood() async throws -> Mood? {
        let date = today.rawValue
        return try await database.read { c in try c.query("SELECT mood FROM mood_entries WHERE profile_id=? AND local_date=?", [.text(profile.rawValue.uuidString),.text(date)]).first?["mood"]?.string.flatMap(Mood.init(rawValue:)) }
    }
}
