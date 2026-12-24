import Foundation
struct ProfileRepository: Sendable {
    let database: DatabaseStore
    let clock: any AppClock
    let ids: any IDGenerator
    init(database: DatabaseStore, clock: any AppClock = SystemClock(), ids: any IDGenerator = UUIDGenerator()) {
        self.database = database; self.clock = clock; self.ids = ids
    }
    func current() async throws -> (id:ProfileID,timezone:TimeZone) {
        try await database.read { c in
            guard let row=try c.query("SELECT id,timezone FROM profiles").first,
                  let raw=row["id"]?.string,let id=UUID(uuidString:raw),let timezone=TimeZone(identifier:row["timezone"]?.string ?? "") else {throw PRPError.database("Invalid local profile")}
            return (ProfileID(id),timezone)
        }
    }
    func createIfNeeded(timezone: TimeZone) async throws -> ProfileID {
        let proposed = ids.next(), now = Int64(clock.now.timeIntervalSince1970 * 1000)
        return try await database.transaction { c in
            if let raw = try c.query("SELECT id FROM profiles").first?["id"]?.string, let id = UUID(uuidString: raw) { return ProfileID(id) }
            try c.execute("INSERT INTO profiles(id,timezone,created_at,updated_at) VALUES(?,?,?,?)", [.text(proposed.uuidString),.text(timezone.identifier),.integer(now),.integer(now)])
            return ProfileID(proposed)
        }
    }
    func set(_ key: String, value: String, profile: ProfileID) async throws {
        try await database.transaction { c in try c.execute("INSERT INTO app_settings(profile_id,key,value) VALUES(?,?,?) ON CONFLICT(profile_id,key) DO UPDATE SET value=excluded.value", [.text(profile.rawValue.uuidString),.text(key),.text(value)]) }
    }
    func settings(profile: ProfileID) async throws -> [String:String] {
        try await database.read { c in Dictionary(uniqueKeysWithValues: try c.query("SELECT key,value FROM app_settings WHERE profile_id=?", [.text(profile.rawValue.uuidString)]).map { ($0["key"]!.string!, $0["value"]!.string!) }) }
    }
}
