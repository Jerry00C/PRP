import Foundation
import SwiftUI
import MindModel
import CloudCore

/// 一念 (docs/mocks/PRP_UI_Mock_v5_Mind.html, 2026-11-29): the Home mood row, the Home 一念 card and the 一念 page.
/// The backend decides and computes everything (backend/src/prp_backend/api_mind.py); this class sends what the user
/// wants to do, one request after another, and shows the screen the backend returns.
@MainActor
final class MindController: ObservableObject {
    @Published private(set) var screen = MindScreen()
    /// The sheet after a tap on a Home mood: the record is already saved; the sheet changes its mood and line.
    @Published var quick: EntryDraft?
    /// 「添加心情」 (id nil) or a record opened on the 一念 page.
    @Published var editor: EntryDraft?
    /// 「心情 ⚙」 and its 「新心情」/ 编辑 dialog.
    @Published var moodsOpen = false
    @Published var moodDialog: MoodDraft?
    @Published var toast: String?
    @Published var error: String?
    /// How many days the 一念 page shows; more when it scrolls to the end.
    @Published var dayLimit = 30 { didSet { if dayLimit != oldValue { Task { await reload() } } } }
    /// Called with today's mood id and colour set whenever they may have changed (the App theme follows).
    var onTodayMood: (_ moodId: String?, _ themeId: String) -> Void = { _, _ in }

    let api: API
    var onSignedOut: () -> Void = {}
    let timeZone: String
    private var tail: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    /// The time of the record opened in the editor: unchanged → not sent (the record keeps its own time zone).
    private var openedAt: Date?

    init(api: API, timeZone: TimeZone = .current) {
        self.api = api
        self.timeZone = timeZone.identifier
    }

    var today: String { screen.today }
    var visibleMoods: [MindMood] { screen.visibleMoods }
    var todayMoodId: String? { screen.todayMoodId }
    var recent: [TileRow] { screen.recent }
    var days: [DayGroup] { screen.days }
    var hasMoreDays: Bool { screen.hasMoreDays }

    func now() -> Date { Date() }

    private func fetch() async throws -> MindScreen {
        try await api.get("v1/mind/screen", [URLQueryItem(name: "limit", value: String(dayLimit))])
    }

    private func show(_ s: MindScreen) {
        screen = s
        onTodayMood(s.todayMoodId, s.todayThemeId)
    }

    /// Loads 一念; an account without moods gets the 5 built-in ones first.
    func load() async throws {
        var s = try await fetch()
        if s.moods.isEmpty {
            try await api.post("v1/mind/seed")
            s = try await fetch()
        }
        show(s)
    }

    func reload() async {
        await tail?.value
        do { show(try await fetch()) }
        catch { if (error as? CloudError) == .signedOut { onSignedOut() } }
    }

    /// A new day (the App came back): the screen is asked again.
    func refreshToday() { Task { await reload() } }

    func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    /// Runs writes one after another; after each the screen is asked again. A refusal shows its message; `done` runs
    /// only when it worked.
    private func perform(toast: String? = nil, _ write: @escaping () async throws -> WriteAnswer,
                         done: @escaping (WriteAnswer) -> Void = { _ in }) {
        let previous = tail
        tail = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            do {
                let a = try await write()
                done(a)
                if let toast { self.show(toast) }
                self.show(try await self.fetch())
            } catch let e as CloudError {
                switch e {
                case .signedOut: self.onSignedOut()
                case .refused(let m): self.show(m)
                default: self.error = "\(e.message)。刚才的修改没有保存。"
                }
                if let s = try? await self.fetch() { self.show(s) }
            } catch {
                self.error = "保存失败：\(error.localizedDescription)"
            }
        }
    }

    private func entryBody(_ d: EntryDraft, withTime: Bool) -> [String: Any] {
        var b: [String: Any] = ["moodId": d.moodId ?? "", "text": d.text]
        if withTime { b["at"] = API.isoString(d.at, timeZone: timeZone) }
        return b
    }

    // MARK: Home

    /// A tap on a Home mood: recorded now, then the sheet for a line.
    func quickRecord(_ moodId: String) {
        let at = now()
        perform({ [api] in try await api.post("v1/mind/entries", ["moodId": moodId]) }) { [weak self] a in
            guard let self, let id = a.string("id") else { return }
            self.quick = EntryDraft(id: id, moodId: moodId, at: at, timeZone: self.timeZone)
        }
    }

    /// The sheet's mood chips change the record right away (Home highlight and theme follow).
    func quickMood(_ moodId: String) {
        guard var d = quick, let id = d.id else { return }
        d.moodId = moodId
        quick = d
        let body = entryBody(d, withTime: false)
        perform({ [api] in try await api.put("v1/mind/entries/\(id)", body) })
    }

    /// 「完成」 or the sheet closed: the line is saved.
    func finishQuick() {
        guard let d = quick, let id = d.id else { return }
        quick = nil
        let body = entryBody(d, withTime: false)
        perform({ [api] in try await api.put("v1/mind/entries/\(id)", body) })
    }

    /// 「删掉这条」 on the Home sheet: the record just made (one tap).
    func deleteQuick() {
        guard let id = quick?.id else { return }
        quick = nil
        perform(toast: "已删掉", { [api] in try await api.delete("v1/mind/entries/\(id)") })
    }

    // MARK: 一念 page

    func openAdd() { openedAt = nil; editor = EntryDraft(at: now(), timeZone: timeZone) }

    func open(_ entryId: String) {
        Task {
            do {
                let d: EntryDraft = try await api.get("v1/mind/entries/\(entryId)")
                openedAt = d.at; editor = d
            } catch { show((error as? CloudError)?.message ?? error.localizedDescription) }
        }
    }

    func saveEditor(_ d: EntryDraft) {
        let new = d.id == nil
        let body = entryBody(d, withTime: new || d.at != openedAt)
        perform(toast: new ? "已记下" : "已保存", { [api] in
            if let id = d.id { return try await api.put("v1/mind/entries/\(id)", body) }
            return try await api.post("v1/mind/entries", body)
        }) { [weak self] _ in self?.editor = nil }
    }

    func deleteEditor() {
        guard let id = editor?.id else { return }
        perform(toast: "已删掉", { [api] in try await api.delete("v1/mind/entries/\(id)") }) { [weak self] _ in self?.editor = nil }
    }

    // MARK: 心情 ⚙

    func saveMood(_ d: MoodDraft) {
        let body: [String: Any] = ["symbol": d.symbol, "name": d.name, "color": d.color]
        perform(toast: d.id == nil ? "已添加" : "已保存", { [api] in
            if let id = d.id { return try await api.put("v1/mind/moods/\(id)", body) }
            return try await api.post("v1/mind/moods", body)
        }) { [weak self] _ in self?.moodDialog = nil }
    }

    func setHidden(_ id: String, _ hidden: Bool) {
        perform({ [api] in try await api.post("v1/mind/moods/\(id)/hidden", ["hidden": hidden]) })
    }

    func deleteMood(_ id: String) {
        perform(toast: "已删除", { [api] in try await api.delete("v1/mind/moods/\(id)") }) { [weak self] _ in self?.moodDialog = nil }
    }

    func moveMoods(from: IndexSet, to: Int) {
        var ids = screen.moods.map(\.id)
        ids.move(fromOffsets: from, toOffset: to)
        perform({ [api] in try await api.put("v1/mind/moods/order", ["ids": ids]) })
    }
}
