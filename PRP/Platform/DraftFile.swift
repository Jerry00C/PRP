import Foundation

/// The in-progress training draft (Spec `active`), the one piece of Health kept on the phone (2026-12-18): it is
/// saved after every action, so it must work offline. One file per account in Application Support/drafts.
final class DraftFile {
    let url: URL
    init(url: URL) { self.url = url }

    /// The draft for an account (`key` = user id, or the UI-test id).
    static func forAccount(_ key: String) throws -> DraftFile {
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("drafts", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = key.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return DraftFile(url: dir.appendingPathComponent("\(safe)-active.json"))
    }

    func load() -> String? { (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } }

    /// nil deletes it. Returns false when the file could not be written.
    @discardableResult
    func save(_ json: String?) -> Bool {
        guard let json else { try? FileManager.default.removeItem(at: url); return true }
        do { try Data(json.utf8).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); return true }
        catch { return false }
    }
}
