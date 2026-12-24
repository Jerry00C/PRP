import Foundation
import HealthModel
import HealthDomain

public enum TrainingRules {


    /// ISO 8601 timestamp with the device's offset, e.g. 2026-11-25T16:30:00+08:00.
    public static func timestamp(_ d: Date, timeZone: TimeZone = .current) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = timeZone
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: d)
    }
}
