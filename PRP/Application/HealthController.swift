import Foundation
import SwiftUI
import HealthModel
import HealthDomain
import HealthCloud
import CloudCore
import HealthRuntime
import UserNotifications
import AudioToolbox
import UIKit

/// The 瑜伽「记录」 dialog's fields.
struct YogaRecordDraft: Equatable {
    var sessionId: String
    var completed: Bool
    var feel: Feel?
    var note: String
}

/// The Health area's state for the UI. The backend (backend/src/prp_backend) decides every change: this class sends
/// what the user wants to do, one request after another, and patches its copy of the rows with what each write
/// changed. The training in progress (timer, pages, drafts) stays on the phone until 完成.
@MainActor
final class HealthController: ObservableObject {
    @Published private(set) var state = HealthState()
    @Published private(set) var today: String
    @Published var weekStart: String { didSet { if weekStart != oldValue { schedule(.train) } } }
    @Published var selectedDate: String { didSet { if selectedDate != oldValue { schedule(.train) } } }
    @Published var toast: String?
    @Published var error: String?
    @Published var weightUnit: WeightUnit = .kg
    @Published var runUnit: RunDisplayUnit = .kmh            // default km/h (mock v3, 2026-11-28)
    @Published var importFlow: ImportFlow?
    // Diet (step 4)
    @Published var dietWeek: String { didSet { if dietWeek != oldValue { schedule(.diet) } } }
    @Published var dietDate: String { didSet { if dietDate != oldValue { schedule(.diet) } } }
    @Published var mealEditor: MealEditor?
    /// 「编辑整天」 page (mock v3 §3) and the 「清空」 confirmation (date).
    @Published var dayPlan: DayPlanDraft?
    @Published var clearDayAsk: String?
    @Published var mealTypesOpen = false
    /// Home → Health 🗑 Clear: the confirmation dialog (2026-11-29).
    @Published var clearAllAsk = false
    /// 瑜伽「记录」 dialog (mock v4 §1).
    @Published var yogaRecord: YogaRecordDraft?
    /// 饮食：保存一餐 / 一天 / 一周 and the 「全部替换？」 confirmation (mock v7 §6).
    @Published var dietSave: DietSaveFlow?
    /// Mine → 模板 → 改 (mock v7 §9).
    @Published var templateEdit: TemplateEdit?
    @Published var applyAsk: ApplyAsk?
    /// 训练结束 / 训练历史: 保存变体、保存训练 (mock v7 §5).
    @Published var saveFlow: SaveFlow?
    /// 「编辑记录」 page (mock v4 §4).
    @Published var recordEditor: RecordDraft?
    /// 训练计划编辑 (mock v3 §2): the 「新建训练」 dialog (date), the 「编辑训练」 page, 「添加动作」, 「调整」, 「新建超级组」.
    @Published var newSessionDate: String?
    @Published var sessionEditor: SessionDraft?
    @Published var pickerOpen = false
    @Published var adjustTarget: AdjustTarget?
    @Published var supersetFormOpen = false
    // Mine (step 5)
    @Published var mineTab = MineTab.library
    @Published var libraryType: CategoryType?
    /// 动作库 filter 「超级组」 (mock v7 §1).
    @Published var librarySupersetsOnly = false
    @Published var trainingRange: HistoryRange
    @Published var mealRange: HistoryRange
    @Published var foodCategory = IngredientCategory.food
    @Published var foodTag: MacroTag?
    @Published var goalWeek: String
    @Published var mineDialog: MineDialog?
    @Published var exportFlow: ExportFlow?
    /// The in-progress training (Spec `active`), saved after every action.
    @Published private(set) var runtime: TrainingRuntime? {
        didSet { if runtime?.active.sessionId != oldValue?.active.sessionId { schedule(.train) } }
    }
    /// The pages as the backend computed them (refreshed after every write and when the week or day changes).
    @Published private(set) var trainPage: TrainPage?
    @Published private(set) var dietPage: DietPage?
    @Published private(set) var templatesPage: TemplatesPage?
    /// 「＋ 食材」: the food library in groups.
    @Published private(set) var pickerGroups: [PickerGroup] = []
    /// Goes up after every write: views showing a read route ask again (see `Remote`).
    @Published private(set) var version = 0
    @Published var sessionPresented = false {
        didSet { UIApplication.shared.isIdleTimerDisabled = sessionPresented }   // screen stays on during training
    }
    /// Toasts shown inside the full-screen training.
    @Published var sessionToast: String?
    /// 完成 is being saved (it needs the network).
    @Published private(set) var finishing = false
    /// Shown once the App is unlocked (e.g. 「App 被关闭过，训练已暂停」).
    var pendingNotice: String?
    /// UI tests skip the system permission prompt.
    var asksNotificationPermission = true

    /// The backend: `rows` loads the Health rows, `api` sends every change. Only the training draft stays on the phone.
    let rows: ItemsAPI
    let api: API
    let draft: DraftFile
    private var cache = RowCache()
    /// The last queued request: requests run one after another, in the order the user made them.
    private var tail: Task<Void, Never>?
    /// A write failed and reloading did not work either: reload when the App comes back.
    private(set) var needsReload = false
    /// The cloud said the login is no longer valid.
    var onSignedOut: () -> Void = {}
    private let fixedToday: String?
    private var toastTask: Task<Void, Never>?

    init(rows: ItemsAPI, api: API, draft: DraftFile, fixedToday: String? = nil) {
        self.rows = rows
        self.api = api
        self.draft = draft
        self.fixedToday = fixedToday
        let t = fixedToday ?? HealthDate.today()
        today = t
        weekStart = HealthDate.monday(of: t)
        selectedDate = t
        dietWeek = HealthDate.monday(of: t)
        dietDate = t
        trainingRange = HistoryRange(today: t)
        mealRange = HistoryRange(today: t)
        goalWeek = HealthDate.monday(of: t)
    }

    /// Loads everything from the backend. A training draft left on the phone is paused at the moment the App went away.
    func load() async throws {
        cache = RowCache(try await rows.load(.health))
        try decode()
        needsReload = false
        if let json = draft.load(), let a = try? JSONDecoder().decode(ActiveSession.self, from: Data(json.utf8)),
           let s = state.session(a.sessionId), s.status != .done {
            keepInProgress(a.sessionId)
            let (recovered, message) = TrainingRuntime.recover(a)
            runtime = TrainingRuntime(state: state, active: recovered)
            draft.save(Self.json(recovered))
            pendingNotice = message
        } else if draft.load() != nil {
            draft.save(nil)
        }
        try await loadPages()
    }

    /// Reloads from the backend (after a failed write, or when the App comes back); the running training stays.
    func reload() async {
        await tail?.value
        do {
            cache = RowCache(try await rows.load(.health))
            try decode()
            needsReload = false
            if let r = runtime { keepInProgress(r.active.sessionId); runtime = TrainingRuntime(state: state, active: r.active) }
            schedule(.train, .diet, .templates); version += 1
        } catch {
            needsReload = true
            if (error as? CloudError) == .signedOut { onSignedOut() }
        }
    }

    private func decode() throws {
        let loaded = try HealthCloud.load(cache.all)
        state = loaded.state
        weightUnit = loaded.prefs["unit"].flatMap(WeightUnit.init) ?? .kg
        runUnit = loaded.prefs["runUnit"].flatMap(RunDisplayUnit.init) ?? .kmh
    }

    /// The training on the phone is in progress even if 「开始」 did not reach the backend (started offline): sent again.
    private func keepInProgress(_ sessionId: String) {
        guard let s = state.session(sessionId), s.status == .planned else { return }
        perform(quiet: true) { try await $0.post("v1/health/sessions/\(sessionId)/start") }
    }

    // MARK: requests

    /// Queues a write after the earlier ones; its changes patch the rows. nil when it did not work (already shown,
    /// unless `quiet`).
    @discardableResult
    private func enqueue(quiet: Bool = false, _ write: @escaping (API) async throws -> WriteAnswer) -> Task<WriteAnswer?, Never> {
        let previous = tail
        let api = self.api
        let t = Task { [weak self] () -> WriteAnswer? in
            await previous?.value
            do {
                let a = try await write(api)
                self?.patch(a.changes)
                return a
            } catch {
                if !quiet { self?.failed(error, write: true) }
                return nil
            }
        }
        tail = Task { _ = await t.value }
        return t
    }

    /// A write; `toast` and `done` follow only when it worked. A refusal shows the backend's message.
    func perform(_ toast: String? = nil, quiet: Bool = false, _ write: @escaping (API) async throws -> WriteAnswer,
                 done: @escaping (WriteAnswer) -> Void = { _ in }) {
        let t = enqueue(quiet: quiet, write)
        Task { [weak self] in
            guard let a = await t.value else { return }
            if let toast { self?.show(toast) }
            done(a)
        }
    }

    func perform(_ write: @escaping (API) async throws -> WriteAnswer, done: @escaping (WriteAnswer) -> Void) {
        perform(nil, write, done: done)
    }

    /// A read after the queued writes (drafts for an editor, …).
    func fetch<T: Decodable>(_ path: String, _ query: [URLQueryItem] = [], as type: T.Type = T.self,
                             then: @escaping (T) -> Void) {
        let previous = tail
        let api = self.api
        Task { [weak self] in
            await previous?.value
            do { then(try await api.get(path, query, as: T.self)) }
            catch { self?.failed(error, write: false) }
        }
    }

    /// A read for a view, after the queued writes; nil when it did not work (shown).
    func read<T: Decodable>(_ path: String, _ query: [URLQueryItem] = [], as type: T.Type = T.self) async -> T? {
        await tail?.value
        do { return try await api.get(path, query, as: T.self) }
        catch { if !(error is CancellationError), (error as? URLError)?.code != .cancelled { failed(error, write: false) }; return nil }
    }

    /// A computation on a draft for a view (nothing saved); nil when it did not work (shown).
    func computed<T: Decodable>(_ path: String, _ body: [String: Any], as type: T.Type = T.self) async -> T? {
        do { return try await api.compute(path, body, as: T.self) }
        catch { failed(error, write: false); return nil }
    }

    /// A computation on a draft being edited (nothing saved).
    func compute<T: Decodable>(_ path: String, _ body: [String: Any], as type: T.Type = T.self, then: @escaping (T) -> Void) {
        let api = self.api
        Task { [weak self] in
            do { then(try await api.compute(path, body, as: T.self)) }
            catch { self?.failed(error, write: false) }
        }
    }

    private func patch(_ ops: CloudOps) {
        cache.apply(ops)
        do { try decode() } catch { needsReload = true; Task { await reload() } }
        schedule(.train, .diet, .templates)
        version += 1
    }

    private func failed(_ e: Error, write: Bool) {
        switch e as? CloudError {
        case .signedOut?: onSignedOut()
        case .refused(let m)?: show(m)
        default:
            error = write ? "\(Self.message(e))。刚才的修改没有保存。" : Self.message(e)
            if write { Task { await reload() } }
        }
    }

    static func message(_ e: Error) -> String { (e as? CloudError)?.message ?? e.localizedDescription }

    /// A draft as a body; nil when it cannot be encoded (shown).
    private func body(_ value: some Encodable, drop: Set<String> = []) -> [String: Any]? {
        do { return try API.body(value, drop: drop) } catch { show("保存失败：\(error.localizedDescription)"); return nil }
    }

    var format: TrainFormat { TrainFormat(weightUnit: weightUnit, runUnit: runUnit) }
    /// The days that can be shown (from the last page).
    var window: CalendarWindow? { trainPage?.window ?? dietPage?.window }

    // MARK: pages

    enum Page { case train, diet, templates }
    private var due: Set<Page> = []
    private var generation: [Page: Int] = [:]

    /// Asks for the pages again once the current changes are done (several changes → one request each).
    func schedule(_ pages: Page...) {
        let first = due.isEmpty
        due.formUnion(pages)
        guard first else { return }
        DispatchQueue.main.async { [weak self] in self?.refreshDue() }
    }

    private func refreshDue() {
        let pages = due
        due = []
        for p in pages {
            let g = (generation[p] ?? 0) + 1
            generation[p] = g
            switch p {
            case .train:
                var q = [URLQueryItem(name: "weekStart", value: weekStart), URLQueryItem(name: "selected", value: selectedDate)]
                if let id = runtime?.active.sessionId { q.append(URLQueryItem(name: "active", value: id)) }
                fetch("v1/health/pages/train", q, as: TrainPage.self) { [weak self] v in if self?.generation[.train] == g { self?.trainPage = v } }
            case .diet:
                let q = [URLQueryItem(name: "weekStart", value: dietWeek), URLQueryItem(name: "date", value: dietDate)]
                fetch("v1/health/pages/diet", q, as: DietPage.self) { [weak self] v in if self?.generation[.diet] == g { self?.dietPage = v } }
            case .templates:
                let api = self.api
                Task { [weak self] in
                    do {
                        async let rows = api.get("v1/health/templates", as: TemplateRows.self)
                        async let cards = api.get("v1/health/session-templates", as: [TemplateCard].self)
                        async let weeks = api.get("v1/health/macro-week-templates", as: [MacroWeekCard].self)
                        async let picker = api.get("v1/health/food-picker", as: [PickerGroup].self)
                        let v = TemplatesPage(rows: try await rows, sessionCards: try await cards, macroWeekCards: try await weeks)
                        let groups = try await picker
                        if self?.generation[.templates] == g { self?.templatesPage = v; self?.pickerGroups = groups }
                    } catch { self?.failed(error, write: false) }
                }
            }
        }
    }

    /// The pages for the first screen (awaited, so the App opens with them).
    private func loadPages() async throws {
        var q = [URLQueryItem(name: "weekStart", value: weekStart), URLQueryItem(name: "selected", value: selectedDate)]
        if let id = runtime?.active.sessionId { q.append(URLQueryItem(name: "active", value: id)) }
        async let t = api.get("v1/health/pages/train", q, as: TrainPage.self)
        async let d = api.get("v1/health/pages/diet", [URLQueryItem(name: "weekStart", value: dietWeek), URLQueryItem(name: "date", value: dietDate)],
                              as: DietPage.self)
        trainPage = try await t
        dietPage = try await d
        schedule(.templates)
    }

    // MARK: calendar

    /// The backend moves the week (or says why not).
    private func step(_ from: String, by days: Int, then: @escaping (String, String) -> Void) {
        let q = [URLQueryItem(name: "weekStart", value: from), URLQueryItem(name: "by", value: String(days))]
        fetch("v1/health/calendar/step", q, as: [String: String].self) { r in
            if let ws = r["weekStart"], let sel = r["selected"] { then(ws, sel) }
        }
    }

    func shiftWeek(_ days: Int) { step(weekStart, by: days) { [weak self] ws, sel in self?.weekStart = ws; self?.selectedDate = sel } }

    func backToToday() { weekStart = HealthDate.monday(of: today); selectedDate = today }

    func select(_ d: String) { if window?.contains(d) ?? true { selectedDate = d } }

    /// Called when the app becomes active: a new day moves the calendar to it.
    func refreshToday() {
        guard fixedToday == nil else { return }
        let t = HealthDate.today()
        if t != today { today = t; backToToday(); dietBackToToday(); trainingRange = HistoryRange(today: t); mealRange = HistoryRange(today: t); goalWeek = HealthDate.monday(of: t) }
    }

    /// Home card: done sessions in the last 7 days and their minutes.
    var weekSummary: (sessions: Int, minutes: Int) { (trainPage?.weekSummary.sessions ?? 0, trainPage?.weekSummary.minutes ?? 0) }

    func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: diet (Spec「Diet 与 macro 目标」)

    func shiftDietWeek(_ days: Int) { step(dietWeek, by: days) { [weak self] ws, sel in self?.dietWeek = ws; self?.dietDate = sel } }

    func dietBackToToday() { dietWeek = HealthDate.monday(of: today); dietDate = today }
    func selectDiet(_ d: String) { if window?.contains(d) ?? true { dietDate = d } }

    private static func path(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(["/"])) ?? s }
    private func meal(_ id: String) -> String { "v1/health/meals/\(Self.path(id))" }

    func logMeal(_ id: String) { perform("Logged") { [meal = meal(id)] in try await $0.post(meal + "/log") } }
    func undoMeal(_ id: String) { perform { [meal = meal(id)] in try await $0.post(meal + "/undo") } }

    func toggleSkip(_ id: String) {
        guard let m = state.meals.first(where: { $0.id == id }) else { return }
        let word = m.date == today ? "今天" : HealthDate.short(m.date) + " "
        let skip = m.skipped != true
        perform(skip ? "\(state.mealName(m.mealSession)) · \(word)不吃" : "已恢复") { [meal = meal(id)] in
            try await $0.post(meal + "/skip", ["skipped": skip])
        }
    }

    /// 「＋ 安排」: an empty meal, then the editor.
    func arrange(_ session: MealSession) {
        let date = dietDate
        let id = Meal.makeId(date: date, session: session)
        if state.meals.contains(where: { $0.id == id }) { editMeal(id); return }
        perform({ try await $0.post("v1/health/meals/arrange", ["date": date, "session": session.rawValue]) }) { [weak self] _ in
            self?.editMeal(id)
        }
    }

    // MARK: 整天的饮食计划

    func openDayPlan() { fetch("v1/health/days/\(dietDate)/plan", as: DayPlanDraft.self) { [weak self] in self?.dayPlan = $0 } }

    func saveDayPlan() {
        guard let d = dayPlan, let b = body(d, drop: ["date"]) else { return }
        perform({ try await $0.put("v1/health/days/\(d.date)/plan", b) }) { [weak self] a in
            guard let self else { return }
            self.dayPlan = nil
            self.show(a.changes.isEmpty ? "没有改动" : "已保存\(self.dayWord(d.date))的计划")
        }
    }

    func clearDay(_ date: String) {
        perform("已清空\(dayWord(date))的计划", { try await $0.delete("v1/health/days/\(date)/plan") }) { [weak self] _ in
            self?.clearDayAsk = nil; self?.dayPlan = nil
        }
    }

    func deleteMeal(_ id: String) {
        guard let m = state.meals.first(where: { $0.id == id }) else { return }
        perform("已删除 \(state.mealName(m.mealSession))") { [meal = meal(id)] in try await $0.delete(meal) }
    }

    // MARK: 餐次设置

    func addMealType(_ name: String, then: @escaping () -> Void = {}) {
        perform("已添加餐次", { try await $0.post("v1/health/meal-types", ["name": name]) }) { _ in then() }
    }
    func renameMealType(_ id: String, _ name: String) { perform { try await $0.put("v1/health/meal-types/\(id)", ["name": name]) } }
    func setMealTypeHidden(_ id: String, _ hidden: Bool) { perform { try await $0.post("v1/health/meal-types/\(id)/hidden", ["hidden": hidden]) } }
    func moveMealTypes(_ ids: [String]) { perform { try await $0.put("v1/health/meal-types/order", ["ids": ids]) } }
    func deleteMealType(_ id: String) {
        let name = state.mealType(MealSession(id))?.name ?? ""
        perform("已删除餐次 \(name)") { try await $0.delete("v1/health/meal-types/\(id)") }
    }

    // MARK: 训练计划编辑

    static func newId(_ prefix: String) -> String { "\(prefix)_\(Int(Date().timeIntervalSince1970 * 1000))" }

    func createSession(date: String, type: CategoryType, title: String, start: String, minutes: String) {
        let d = SessionDraft(date: date, type: type, title: title, plannedStart: start, plannedMin: minutes, items: [])
        if type == .yoga {                                       // the video (or none) is chosen on the editor page, then saved
            newSessionDate = nil
            sessionEditor = d
            return
        }
        guard let b = body(d, drop: ["id"]) else { return }
        perform({ try await $0.post("v1/health/sessions", b) }) { [weak self] a in
            self?.newSessionDate = nil
            if let id = a.string("sessionId") { self?.editSession(id) }
        }
    }

    func editSession(_ id: String) {
        fetch("v1/health/sessions/\(id)/draft", as: SessionDraft.self) { [weak self] in self?.sessionEditor = $0 }
    }

    func saveSessionEditor() {
        guard let d = sessionEditor, let b = body(d, drop: ["id"]) else { return }
        perform("已保存训练", { api in
            if let id = d.id { return try await api.put("v1/health/sessions/\(id)", b) }
            return try await api.post("v1/health/sessions", b)
        }) { [weak self] _ in self?.sessionEditor = nil; self?.select(d.date) }
    }

    func deleteSession(_ id: String) {
        perform("已删除这次训练", { try await $0.delete("v1/health/sessions/\(id)") }) { [weak self] _ in self?.sessionEditor = nil }
    }

    func addPicked(_ items: [SessionDraft.Item]) { sessionEditor?.items += items; pickerOpen = false }

    /// 「只改这次」 / 「改动作库里的变体」 (and the library's 编辑变体).
    func adjust(onlyThis: Bool, form: AdjustForm, name: String? = nil) {
        guard let target = adjustTarget, let f = body(form) else { return }
        switch target {
        case .workout(let wid):
            perform(onlyThis ? "只改了这次" : "已改动作库里的变体", {
                try await $0.post("v1/health/workouts/\(wid)/adjust", ["scope": onlyThis ? "thisOnly" : "library", "form": f])
            }) { [weak self] a in
                guard let self else { return }
                if onlyThis, let i = self.sessionEditor?.items.firstIndex(where: { $0.id == wid }) {
                    self.sessionEditor?.items[i].exerciseId = a.string("exerciseId")
                }
                self.adjustTarget = nil
            }
        case .variant(let vid):
            perform("变体已保存", { try await $0.put("v1/health/variants/\(vid)", ["name": name ?? "", "form": f]) }) { [weak self] _ in
                self?.adjustTarget = nil
            }
        case .superset: return
        }
    }

    func adjustSuperset(onlyThis: Bool, rounds: String, rest: String) {
        guard case .superset(let wid)? = adjustTarget else { return }
        perform(onlyThis ? "只改了这次" : "已改动作库里的超级组", {
            try await $0.post("v1/health/workouts/\(wid)/superset", ["onlyThis": onlyThis, "rounds": rounds, "rest": rest])
        }) { [weak self] a in
            guard let self else { return }
            if onlyThis, let i = self.sessionEditor?.items.firstIndex(where: { $0.id == wid }) {
                self.sessionEditor?.items[i].supersetId = a.string("supersetId")
            }
            self.adjustTarget = nil
        }
    }

    func addSuperset(name: String, exerciseIds: [String], rounds: String, rest: String, then: @escaping () -> Void = {}) {
        perform("已添加超级组", {
            try await $0.post("v1/health/supersets", ["name": name, "exerciseIds": exerciseIds, "rounds": rounds, "rest": rest])
        }) { _ in then() }
    }

    /// 「今天」 or 「 11/25 」.
    func dayWord(_ d: String) -> String { d == today ? "今天" : " \(HealthDate.short(d)) " }

    func editMeal(_ id: String) {
        guard let m = state.meals.first(where: { $0.id == id }) else { return }
        mealEditor = MealEditor(mealId: id, rows: m.items.map { MealEditor.Row(ingredientId: $0.ingredientId, text: DietFormat.qty($0.qty) == "适量" ? "" : DietFormat.qty($0.qty)) })
    }

    /// Editor Save draft / Log / Update log.
    func saveMeal(_ e: MealEditor, log: Bool) {
        guard let items = e.items else { show("请输入大于 0、不超过 10000 的数量，或留空表示适量"); return }
        let list: [[String: Any]] = items.map { ["ingredientId": $0.ingredientId, "qty": $0.qty.map { $0 as Any } ?? NSNull()] }
        perform(log ? "Logged" : "Draft saved", { [meal = meal(e.mealId)] in try await $0.put(meal, ["items": list, "log": log]) }) { [weak self] _ in
            self?.mealEditor = nil
        }
    }

    // MARK: Mine (Spec「Mine」)

    /// `then` gets the saved exercise's id.
    func saveCategory(_ d: CategoryDraft, then: @escaping (String) -> Void = { _ in }) {
        guard let b = body(d, drop: ["id"]) else { return }
        perform("已保存", { api in
            if let id = d.id { return try await api.put("v1/health/categories/\(id)", b) }
            return try await api.post("v1/health/categories", b)
        }) { a in if let id = a.string("categoryId") ?? d.id { then(id) } }
    }
    /// After a new exercise is saved its dialog stays open with 「＋ 新变体」 open (2026-11-29).
    @Published var openVariantForm = false

    func addVariant(_ categoryId: String, name: String, form: VariantForm, then: @escaping () -> Void = {}) {
        guard let f = body(form) else { return }
        perform("变体已添加", { try await $0.post("v1/health/categories/\(categoryId)/variants", ["name": name, "form": f]) }) { _ in then() }
    }

    func saveSuperset(_ d: SupersetDraft) {
        guard let b = body(d, drop: ["id"]) else { return }
        perform("已保存", { try await $0.put("v1/health/supersets/\(d.id)", b) }) { [weak self] _ in self?.mineDialog = nil }
    }
    func deleteSuperset(_ id: String) {
        perform("已删除", { try await $0.delete("v1/health/supersets/\(id)") }) { [weak self] _ in self?.mineDialog = nil }
    }

    func deleteVariant(_ id: String) { perform("已删除变体") { try await $0.delete("v1/health/variants/\(id)") } }

    /// Refused (in use): back to the exercise's dialog.
    func deleteCategory(_ id: String) {
        let t = enqueue { try await $0.delete("v1/health/categories/\(id)") }
        Task { [weak self] in
            if await t.value != nil { self?.show("已删除"); self?.mineDialog = nil } else { self?.mineDialog = .category(id) }
        }
    }

    // MARK: yoga (mock v4 §1)

    func openYogaRecord(_ sessionId: String) {
        guard let s = state.session(sessionId) else { return }
        yogaRecord = YogaRecordDraft(sessionId: sessionId, completed: s.completed ?? true, feel: s.feel, note: s.note ?? "")
    }

    func saveYogaRecord(_ d: YogaRecordDraft) {
        let again = state.session(d.sessionId)?.status == .done
        let b: [String: Any] = ["completed": d.completed, "feel": d.feel?.rawValue ?? NSNull(), "note": d.note]
        perform(again ? "记录已更新" : "已记录", { try await $0.post("v1/health/sessions/\(d.sessionId)/yoga", b) }) { [weak self] _ in
            self?.yogaRecord = nil
        }
    }

    // MARK: 编辑记录 (mock v4 §4)

    func editRecord(_ sessionId: String) {
        mineDialog = nil
        if state.session(sessionId)?.type == .yoga { openYogaRecord(sessionId); return }
        fetch("v1/health/sessions/\(sessionId)/record", as: RecordDraft.self) { [weak self] in self?.recordEditor = $0 }
    }

    func addRecordSet(item: Int, part: Int) {
        guard let d = recordEditor, let b = body(d) else { return }
        compute("v1/health/sessions/\(d.sessionId)/record/add-set", ["draft": b, "item": item, "part": part],
                as: RecordDraft.self) { [weak self] in self?.recordEditor = $0 }
    }

    func saveRecordEditor() {
        guard let d = recordEditor, let b = body(d, drop: ["sessionId"]) else { return }
        perform("记录已更新", { try await $0.put("v1/health/sessions/\(d.sessionId)/record", b) }) { [weak self] _ in self?.recordEditor = nil }
    }

    func deleteRecord(_ sessionId: String) {
        perform("记录已删除", { try await $0.delete("v1/health/sessions/\(sessionId)/record") }) { [weak self] _ in self?.mineDialog = nil }
    }

    func saveFood(_ d: FoodDraft, then: @escaping () -> Void = {}) {
        guard let b = body(d, drop: ["id"]) else { return }
        perform(d.category == .supplement ? "补剂已保存" : "食物已保存", { api in
            if let id = d.id { return try await api.put("v1/health/foods/\(id)", b) }
            return try await api.post("v1/health/foods", b)
        }) { _ in then() }
    }

    func deleteFood(_ id: String, then: @escaping () -> Void = {}) {
        perform("已删除", { try await $0.delete("v1/health/foods/\(id)") }) { _ in then() }
    }

    func saveTotalTarget(_ i: MacroInput) {
        guard let b = body(i) else { return }
        perform("总设定已保存") { try await $0.put("v1/health/targets/total", b) }
    }

    func saveDayTarget(_ date: String, _ i: MacroInput, note: String, then: @escaping () -> Void = {}) {
        guard var b = body(i) else { return }
        b["note"] = note
        perform("\(HealthDate.short(date)) 已单独设定", { try await $0.put("v1/health/targets/days/\(date)", b) }) { _ in then() }
    }

    func clearDayTarget(_ date: String) {
        mineDialog = nil
        perform("\(HealthDate.short(date)) 恢复默认") { try await $0.delete("v1/health/targets/days/\(date)") }
    }

    func shiftGoalWeek(_ days: Int) { step(goalWeek, by: days) { [weak self] ws, _ in self?.goalWeek = ws } }

    // MARK: 一周热量 / 模板 (Mine)

    func openSessionTemplate(_ id: String) {
        fetch("v1/health/session-templates/\(id)", as: SessionTemplateDraft.self) { [weak self] in self?.templateEdit = .session($0) }
    }

    func openDietTemplate(_ id: String) {
        fetch("v1/health/diet-templates/\(id)", as: DietTemplateDraft.self) { [weak self] in self?.templateEdit = .diet($0) }
    }

    func saveMacroWeek(_ d: MacroWeekDraft, then: @escaping () -> Void = {}) {
        guard let b = body(d, drop: ["monday"]) else { return }
        perform("已保存这一周", { try await $0.put("v1/health/macro-weeks/\(d.monday)", b) }) { _ in then() }
    }

    func saveMacroWeekTemplate(_ d: MacroWeekDraft, name: String, then: @escaping () -> Void = {}) {
        guard var b = body(d) else { return }
        b["name"] = name
        perform("已存为「\(name)」", { try await $0.post("v1/health/macro-week-templates", b) }) { _ in then() }
    }

    func renameMacroWeekTemplate(_ id: String, _ name: String) {
        perform("已保存", { try await $0.put("v1/health/macro-week-templates/\(id)", ["name": name]) }) { [weak self] _ in
            self?.templateEdit = nil
        }
    }

    /// Mine → 模板 → 删除这个: each kind has its own route.
    func deleteTemplate(_ edit: TemplateEdit) {
        let path: String
        switch edit {
        case .session(let d): guard let id = d.id else { return }; path = "v1/health/session-templates/\(id)"
        case .diet(let d): guard let id = d.id else { return }; path = "v1/health/diet-templates/\(id)"
        case .macroWeek(let id): path = "v1/health/macro-week-templates/\(id)"
        }
        perform("已删除", { try await $0.delete(path) }) { [weak self] _ in self?.templateEdit = nil }
    }

    func saveSessionTemplate(_ d: SessionTemplateDraft, toast: String = "已保存", then: @escaping () -> Void = {}) {
        guard let b = body(d) else { return }
        perform(toast, { try await $0.post("v1/health/session-templates", b) }) { _ in then() }
    }

    // MARK: training (Spec「统一的训练流程」)

    static func json(_ a: ActiveSession) -> String {
        String(decoding: (try? JSONEncoder().encode(a)) ?? Data(), as: UTF8.self)
    }

    /// The backend marks the session in progress; the drafts and the timer are on the phone.
    func start(_ sessionId: String) {
        if let r = runtime {
            if r.active.sessionId == sessionId { resume() } else { show("请先完成或退出当前训练") }
            return
        }
        switch TrainingRuntime.start(sessionId, state: state, at: Date()) {
        case .failure(let e): show(e.message)
        case .success(let (rt, _)):
            perform({ try await $0.post("v1/health/sessions/\(sessionId)/start") }) { [weak self] _ in
                guard let self, self.runtime == nil else { return }
                self.draft.save(Self.json(rt.active))
                self.runtime = TrainingRuntime(state: self.state, active: rt.active)
                self.sessionPresented = true
                if self.asksNotificationPermission { Notifier.requestPermission() }
            }
        }
    }

    func resume() {
        guard runtime != nil else {
            // in progress but no draft left (e.g. an earlier day's): open it again from its records (2026-12-14)
            if let s = state.sessions.first(where: { $0.status == .inProgress }) { reopen(s.id) }
            return
        }
        update { $0.reopen(at: Date()) }                         // a run's timer waits for ▶ Start / 继续
        sessionPresented = true
    }

    /// An in-progress session without a draft on the phone: the drafts start again from the plan.
    private func reopen(_ sessionId: String) {
        switch TrainingRuntime.start(sessionId, state: state, at: Date()) {
        case .failure(let e): show(e.message)
        case .success(let (rt, _)):
            draft.save(Self.json(rt.active))
            runtime = TrainingRuntime(state: state, active: rt.active)
            sessionPresented = true
        }
    }

    /// Applies one action to the running training and saves the draft.
    @discardableResult
    func update<T>(_ f: (inout TrainingRuntime) -> T) -> T? {
        guard var r = runtime else { return nil }
        let out = f(&r)
        runtime = r
        if !draft.save(Self.json(r.active)) { self.error = "训练草稿保存失败" }
        return out
    }

    /// Exit → Save & exit.
    func exitSession() {
        update { $0.exit(at: Date()) }
        sessionPresented = false
    }

    /// Home → Health 🗑 Clear (2026-11-29): deletes everything in Health; the units stay.
    func clearAll() async {
        await tail?.value
        do { _ = try await api.post("v1/health/clear") }
        catch {
            if (error as? CloudError) == .signedOut { onSignedOut() }
            self.error = "清除失败，数据未改变：\(Self.message(error))"; return
        }
        await reload()
        draft.save(nil)
        if runtime != nil { Notifier.cancel() }
        runtime = nil; sessionPresented = false
        clearAllAsk = false; importFlow = nil; exportFlow = nil; mealEditor = nil; dayPlan = nil; clearDayAsk = nil
        mealTypesOpen = false; yogaRecord = nil; recordEditor = nil; newSessionDate = nil; sessionEditor = nil
        pickerOpen = false; adjustTarget = nil; supersetFormOpen = false; mineDialog = nil
        backToToday(); dietBackToToday()
        show("Health 数据已清除")
    }

    /// 完成 → Save: the drafts as they are; the backend writes the records and says what happened.
    func finishSession() async {
        guard let r = runtime, !finishing else { return }
        finishing = true
        defer { finishing = false }
        let sid = r.active.sessionId
        let b: [String: Any]
        do { b = try Self.finishBody(r, at: Date()) }
        catch { self.error = "保存失败，训练仍在进行：\(error.localizedDescription)"; return }
        guard let a = await enqueue(quiet: true, { try await $0.post("v1/health/sessions/\(sid)/finish", b) }).value else {
            self.error = "保存失败，训练仍在进行：请检查网络后再点 Save"
            return
        }
        draft.save(nil)
        runtime = nil
        sessionPresented = false
        Notifier.cancel()
        show(a.string("toast") ?? "已完成")
        // mock v7 §5: after the full-screen training closes, offer to save variants / the training
        if state.session(sid)?.type != .yoga {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.openSaveFlow(sid, step: .pick) }
        }
    }

    /// The finish request: drafts (without the phone-only tick times), the Finish dialog's values, the timer.
    static func finishBody(_ r: TrainingRuntime, at now: Date) throws -> [String: Any] {
        func json(_ v: some Encodable) throws -> Any { try JSONSerialization.jsonObject(with: JSONEncoder().encode(v), options: .fragmentsAllowed) }
        func strip(_ v: Any) -> Any {
            if var o = v as? [String: Any] { o["doneAt"] = nil; return o.mapValues(strip) }
            if let a = v as? [Any] { return a.map(strip) }
            return v
        }
        let input = r.active.finishInput
        return ["drafts": strip(try json(r.active.drafts)), "skipReasons": input.skipReasons,
                "feel": input.feel?.rawValue ?? NSNull(), "distanceKm": input.distanceKm,
                "runRanges": try json(input.runRanges), "seconds": min(86400, max(0, r.seconds(at: now)))]
    }

    // MARK: 饮食的保存和快捷添加 (mock v7 §6)

    func openDaySave(_ date: String) {
        fetch("v1/health/days/\(date)/meal-picks", as: MealPicks.self) { [weak self] p in
            self?.dietSave = DietSaveFlow(kind: .day, date: date, picked: Set(p.defaultPicked))
        }
    }
    func openWeekSave(_ monday: String) { dietSave = DietSaveFlow(kind: .week, date: monday, picked: []) }
    func openMealSave(_ date: String, _ session: MealSession) {
        let f = DietSaveFlow(kind: .meal, date: date, picked: [session.rawValue])
        fetchDietDraft(f)
    }
    func dietSaveNext() {
        guard let f = dietSave else { return }
        if f.kind == .meal, f.picked.isEmpty { show("选一餐"); return }
        if f.kind == .day, f.picked.isEmpty { show("至少放一餐"); return }
        fetchDietDraft(f)
    }

    private func fetchDietDraft(_ flow: DietSaveFlow) {
        var q = [URLQueryItem(name: "kind", value: flow.kind.rawValue)]
        switch flow.kind {
        case .week: q += [URLQueryItem(name: "monday", value: flow.date), URLQueryItem(name: "onlyLogged", value: flow.onlyLogged ? "true" : "false")]
        case .day: q += [URLQueryItem(name: "date", value: flow.date)] + flow.picked.sorted().map { URLQueryItem(name: "picked", value: $0) }
        case .meal: q += [URLQueryItem(name: "date", value: flow.date), URLQueryItem(name: "session", value: flow.picked.first)]
        }
        fetch("v1/health/diet-templates/draft", q, as: DietTemplateDraft.self) { [weak self] d in
            guard let self else { return }
            if d.days.allSatisfy(\.isEmpty) { self.show("至少放一餐"); return }
            var f = flow
            f.draft = d; f.step = 1
            self.dietSave = f
        }
    }

    func saveDietTemplate(_ d: DietTemplateDraft) {
        guard let b = body(d) else { return }
        perform("已保存", { try await $0.post("v1/health/diet-templates", b) }) { [weak self] _ in self?.dietSave = nil; self?.templateEdit = nil }
    }

    /// Adding a saved meal / day / week asks first when something is there (logged meals too are replaced).
    func askApply(_ a: ApplyAction) {
        let dates: [String]
        switch a {
        case .day(_, let d): dates = [d]
        case .week(_, let m): dates = (0..<7).map { HealthDate.adding($0, to: m) }
        case .meal(_, let d, let s): dates = state.meals.contains { $0.id == Meal.makeId(date: d, session: s) && (!$0.items.isEmpty || $0.isLogged) } ? [d] : []
        case .macroWeek(_, let m): dates = (0..<7).map { HealthDate.adding($0, to: m) }
        }
        if case .macroWeek = a {
            let own = dates.filter { d in state.dayTargets.contains { $0.date == d } }
            if own.isEmpty { performApply(a) } else { applyAsk = ApplyAsk(title: "替换这一周的每日设定？", note: "这一周已有 \(own.count) 天单独设定，会全部替换。", action: a) }
            return
        }
        if case .meal(_, let d, let s) = a {
            let m = state.meals.first { $0.id == Meal.makeId(date: d, session: s) }
            if dates.isEmpty { performApply(a) } else {
                applyAsk = ApplyAsk(title: "替换这一餐？", note: "\(state.mealName(s)) 已有安排" + (m?.isLogged == true ? "（已 Log），会取消 Log 再替换。" : "，会替换。"), action: a)
            }
            return
        }
        fetch("v1/health/days/overwrite-note", dates.map { URLQueryItem(name: "date", value: $0) }, as: OverwriteNote.self) { [weak self] r in
            if let note = r.note { self?.applyAsk = ApplyAsk(title: "全部替换？", note: note, action: a) } else { self?.performApply(a) }
        }
    }

    func performApply(_ a: ApplyAction) {
        applyAsk = nil
        switch a {
        case .day(let id, let d):
            perform("已安排 \(HealthDate.short(d))", { try await $0.post("v1/health/diet-templates/\(id)/apply", ["date": d]) }) { [weak self] _ in
                if self?.dayPlan != nil { self?.openDayPlan() }
            }
        case .week(let id, let m):
            perform("已安排这一周") { try await $0.post("v1/health/diet-templates/\(id)/apply", ["monday": m]) }
        case .meal(let id, let d, let s):
            perform("已安排", { try await $0.post("v1/health/diet-templates/\(id)/apply", ["date": d, "session": s.rawValue]) }) { [weak self] _ in
                if self?.mealEditor != nil { self?.editMeal(Meal.makeId(date: d, session: s)) }
            }
        case .macroWeek(let id, let m):
            perform("已套用到这一周") { try await $0.post("v1/health/macro-week-templates/\(id)/apply", ["monday": m]) }
        }
    }

    // MARK: 保存变体 / 保存训练 (mock v7 §5)

    private func templateDraft(_ sessionId: String, replacing: [String: String], then: @escaping (SessionTemplateDraft) -> Void) {
        let q = [URLQueryItem(name: "session", value: sessionId)]
            + replacing.sorted { $0.key < $1.key }.map { URLQueryItem(name: "replace", value: "\($0.key):\($0.value)") }
        fetch("v1/health/session-templates/draft", q, as: SessionTemplateDraft.self, then: then)
    }

    func openSaveFlow(_ sessionId: String, step: SaveFlow.Step) {
        fetch("v1/health/sessions/\(sessionId)/diffs", as: [VariantDiff].self) { [weak self] diffs in
            self?.templateDraft(sessionId, replacing: [:]) { t in
                self?.saveFlow = SaveFlow(sessionId: sessionId, diffs: diffs, step: step == .pick && diffs.isEmpty ? .template : step, template: t)
            }
        }
    }

    /// Page 1 → the drafts of the picked variants.
    func saveFlowNext() {
        guard let f = saveFlow else { return }
        let picked = f.diffs.filter { f.picked.contains($0.id) }
        let api = self.api
        Task { [weak self] in
            var drafts: [VariantSaveDraft] = []
            for d in picked {
                do {
                    drafts.append(try await api.get("v1/health/workouts/\(d.workoutId)/save-variant",
                                                     [URLQueryItem(name: "exerciseId", value: d.exerciseId)], as: VariantSaveDraft.self))
                } catch { self?.failed(error, write: false); return }
            }
            guard var f = self?.saveFlow else { return }
            f.drafts = drafts
            f.step = drafts.isEmpty ? .template : .edit(0)
            self?.saveFlow = f
        }
    }

    /// Page 2: save this variant (or skip it), then the next one, then page 3.
    func saveFlowVariant(_ d: VariantSaveDraft?, at i: Int) {
        guard let f = saveFlow else { return }
        func next(_ f: SaveFlow) {
            var f = f
            f.step = i + 1 < f.drafts.count ? .edit(i + 1) : .template
            if f.step == .template {
                let ready = f
                templateDraft(f.sessionId, replacing: f.replacing) { [weak self] t in var g = ready; g.template = t; self?.saveFlow = g }
            } else { saveFlow = f }
        }
        guard let d, let b = body(d, drop: ["plannedUses"]) else { next(f); return }
        perform(d.asNew ? "已存为新变体" : "变体已更新", { try await $0.post("v1/health/variants/from-record", b) }) { [weak self] a in
            guard var f = self?.saveFlow else { return }
            if let id = a.string("exerciseId") { f.replacing[d.exerciseId] = id }
            next(f)
        }
    }

    func saveFlowTemplate(_ d: SessionTemplateDraft) {
        saveSessionTemplate(d, toast: "已存为训练模板") { [weak self] in self?.saveFlow = nil }
    }

    /// 新建训练 → 用保存的训练: added to that day, then its edit page.
    func applySessionTemplate(_ id: String, date: String) {
        perform("已加到 \(HealthDate.short(date))", { try await $0.post("v1/health/session-templates/\(id)/apply", ["date": date]) }) { [weak self] a in
            self?.newSessionDate = nil
            if let sid = a.string("sessionId") { self?.editSession(sid) }
        }
    }

    func toastInSession(_ m: String) {
        sessionToast = m
        let current = m
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if self?.sessionToast == current { self?.sessionToast = nil }
        }
    }

    /// Every half second while the training screen is open (and when the App comes back).
    func tick() {
        guard var r = runtime else { return }
        let now = Date()
        let events = r.tick(at: now)
        let countdownDone = r.countdownFinished(at: now)                    // mock v7 §4
        let beat = now.timeIntervalSince(r.active.heartbeat ?? .distantPast) > 5
        if countdownDone { Notifier.alert(); toastInSession("倒计时 · 时间到") }
        guard !events.isEmpty || beat || countdownDone else { return }
        if beat { r.heartbeat(at: now) }
        runtime = r
        draft.save(Self.json(r.active))
        for e in events {
            switch e {
            case .targetReached(let m): Notifier.alert(); if let m { toastInSession(m) }
            case .toast(let m): toastInSession(m)
            }
        }
    }

    // MARK: 跑步倒计时 (mock v7 §4)

    func setCountdown(_ text: String) {
        guard let sec = RunRules.parseCountdown(text) else { toastInSession("倒计时 0:01–99:59"); return }
        update { _ = $0.setCountdown(sec) }
    }

    func didEnterBackground() {
        guard let r = runtime else { return }
        update { $0.didEnterBackground(at: Date()) }
        var targets = r.upcomingTargets(after: Date())
        if let end = r.countdownEnds, end > Date() { targets.append((date: end, message: "倒计时 · 时间到")) }
        Notifier.schedule(targets)
    }

    func didBecomeActive() {
        Notifier.cancel()
        guard runtime != nil else { return }
        update { $0.didBecomeActive() }
        tick()
    }

    func showPendingNotice() {
        if let n = pendingNotice { pendingNotice = nil; show(n) }
    }

    func setWeightUnit(_ u: WeightUnit) { weightUnit = u; perform(quiet: true) { try await $0.put("v1/health/settings", ["unit": u.rawValue]) } }
    func setRunUnit(_ u: RunDisplayUnit) { runUnit = u; perform(quiet: true) { try await $0.put("v1/health/settings", ["runUnit": u.rawValue]) } }

    // MARK: export (Spec 导出, prp_records v5)

    func startExport() { exportFlow = ExportFlow(today: today) }

    /// `GET /v1/health/export`: the file (written to the temporary folder for the share sheet) and its preview lines.
    func export(_ f: ExportFlow) async -> ExportedFile? {
        var q: [URLQueryItem] = []
        if let from = f.from { q.append(URLQueryItem(name: "from", value: from)) }
        if let to = f.to { q.append(URLQueryItem(name: "to", value: to)) }
        do {
            let data = try await api.data("v1/health/export", q)
            guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any], let file = o["file"],
                  let name = o["fileName"] as? String else { throw CloudError.server("数据格式不对（v1/health/export）") }
            let summary = (o["summary"] as? [[String]] ?? []).compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                .write(to: url, options: .atomic)
            return ExportedFile(url: url, summary: summary)
        } catch {
            if !(error is CancellationError) { failed(error, write: false) }
            return nil
        }
    }

    // MARK: import (Spec 导入)

    func startImport() { importFlow = ImportFlow(today: today) }

    /// The import as the backend reads it: the file, the dates and the two choices.
    func importBody(_ flow: ImportFlow) -> [String: Any]? {
        guard let file = flow.file else { return nil }
        var b: [String: Any] = ["file": file, "overwriteLibrary": flow.options.overwriteLibrary,
                                "replaceMacroTarget": flow.options.replaceMacroTarget]
        if let from = flow.from { b["from"] = from }
        if let to = flow.to { b["to"] = to }
        return b
    }

    /// `POST /v1/health/import?dryRun=true`: what the import would do, or why the file cannot be imported.
    func previewImport() async {
        guard let flow = importFlow, let b = importBody(flow) else { return }
        do {
            let p = try await api.dryRun("POST", "v1/health/import", b).decode(ImportAnswer.self).preview
            if importFlow?.file == flow.file { importFlow?.preview = p; importFlow?.error = nil }
        } catch {
            if (error as? CloudError) == .signedOut { onSignedOut(); return }
            if error is CancellationError { return }
            importFlow?.preview = nil; importFlow?.error = Self.message(error)
        }
    }

    func read(_ data: Data, name: String) {
        guard var flow = importFlow else { return }
        flow.fileName = name
        flow.options = ImportOptions()
        flow.preview = nil
        if data.count > 2_000_000 { flow.file = nil; flow.error = "文件太大（需小于 2 MB）" }
        else if let text = String(data: data, encoding: .utf8) { flow.file = text; flow.error = nil }
        else { flow.file = nil; flow.error = "无法读取文件" }
        importFlow = flow
    }

    /// Writes the import. Returns false when saving failed (nothing was written).
    @discardableResult
    func commit(_ p: ImportReview) async -> Bool {
        guard let flow = importFlow, let b = importBody(flow) else { return false }
        await tail?.value
        do { _ = try await api.post("v1/health/import", b) }
        catch {
            if (error as? CloudError) == .signedOut { onSignedOut() }
            self.error = "导入失败，App 内数据未改变：\(Self.message(error))"
            return false
        }
        await reload()
        if p.isPlan, let first = p.days.first, window?.contains(first) ?? false {
            weekStart = HealthDate.monday(of: first); selectedDate = first
        }
        let ow = flow.options.overwriteLibrary ? p.diff.conflictCount : 0
        show(p.isPlan
             ? "已导入 · 训练 \(p.sessions.count) 次 · 餐食 \(p.meals.count) 餐" + (p.diff.addedCount > 0 ? " · 新增 \(p.diff.addedCount) 个动作/食材" : "")
             : "已导入 · 新增 \(p.diff.addedCount)" + (ow > 0 ? " · 覆盖 \(ow)" : "") + " 个动作/食材")
        importFlow = nil
        return true
    }
}

/// Date range choices on the export page.
enum ExportRangePreset: String, CaseIterable {
    case last7, last30, week, all
    var title: String {
        switch self { case .last7: "近 7 天"; case .last30: "近 30 天"; case .week: "本周计划"; case .all: "全部数据" }
    }
    func range(today: String) -> DateRange {
        switch self {
        case .last7: DateRange(from: HealthDate.adding(-6, to: today), to: today)
        case .last30: DateRange(from: HealthDate.adding(-29, to: today), to: today)
        case .week: DateRange(from: today, to: HealthDate.adding(6, to: today))
        case .all: .all
        }
    }
}

/// The two choices on the import preview (sent with the import).
struct ImportOptions: Equatable {
    /// 「用文件内容覆盖」 for library entries with the same id but different content (default: keep the App's).
    var overwriteLibrary = false
    /// 「替换 App 的总设定」 (default: off).
    var replaceMacroTarget = false
}

/// Export page dates (mock exportPage).
struct ExportFlow: Equatable {
    var preset: ExportRangePreset? = .last7        // nil = 自定义
    var from: String?
    var to: String?
    init(today: String) { setPreset(.last7, today: today) }
    mutating func setPreset(_ p: ExportRangePreset, today: String) { preset = p; let r = p.range(today: today); from = r.from; to = r.to }
    var range: DateRange { DateRange(from: from, to: to) }
    var rangeText: String { from == nil && to == nil ? "全部数据" : "\(from ?? "最早") — \(to ?? "最晚")" }
}

/// The two-step import page (mock importPage): 1 = dates, 2 = file, preview and confirm.
enum MineTab: String, CaseIterable { case library = "动作", training = "训练", meals = "饮食", foods = "食物", goals = "目标", templates = "模板" }

enum MineDialog: Equatable {
    case category(String?)          // nil = 新动作
    case deleteCategory(String)
    case session(String)
    case mealDay(String)
    case food(String?)              // nil = new
    case dayGoal(String)
    case superset(String)           // 动作库 · 超级组 (mock v7 §1)
}

/// The meal editor (mock drawEditor): quantities as typed; empty = 适量.
/// What the 「调整」 dialog changes.
enum AdjustTarget: Hashable {
    case workout(String)        // a planned workout's variant (两个操作)
    case superset(String)       // a planned workout's superset (两个操作)
    case variant(String)        // 动作库 → 编辑变体 (library only)
}

struct MealEditor: Equatable {
    struct Row: Equatable { var ingredientId: String; var text: String }
    var mealId: String
    var rows: [Row]

    /// nil when a quantity is not a number.
    var items: [PortionItem]? {
        var out: [PortionItem] = []
        for r in rows {
            let t = r.text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            if t.isEmpty { out.append(PortionItem(ingredientId: r.ingredientId, qty: nil)); continue }
            guard let v = Double(t) else { return nil }
            out.append(PortionItem(ingredientId: r.ingredientId, qty: v))
        }
        return out
    }
}

/// Target alerts: vibration + sound in the foreground, system notifications while in the background.
enum Notifier {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func alert() { AudioServicesPlayAlertSound(SystemSoundID(1005)) }

    static func schedule(_ targets: [(date: Date, message: String)]) {
        let c = UNUserNotificationCenter.current()
        c.removeAllPendingNotificationRequests()
        for (i, t) in targets.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = "PRP 训练"
            content.body = t.message
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, t.date.timeIntervalSinceNow), repeats: false)
            c.add(UNNotificationRequest(identifier: "prp.training.\(i)", content: content, trigger: trigger))
        }
    }

    static func cancel() {
        let c = UNUserNotificationCenter.current()
        c.removeAllPendingNotificationRequests()
        c.removeAllDeliveredNotifications()
    }
}

struct ImportFlow: Equatable {
    var step = 1
    var preset: ImportRangePreset? = .default     // nil = 自定义
    var from: String?
    var to: String?
    var fileName = ""
    var file: String?                    // the JSON text as picked
    var preview: ImportReview?           // the backend's preview of it (dates and choices included)
    var error: String?
    var options = ImportOptions()

    init(today: String) { setPreset(.default, today: today) }

    var range: DateRange { DateRange(from: from, to: to) }

    mutating func setPreset(_ p: ImportRangePreset, today: String) {
        preset = p
        let r = p.range(today: today)
        from = r.from; to = r.to
    }

    var rangeText: String {
        from == nil && to == nil ? "全部日期" : "\(from ?? "最早") — \(to ?? "最晚")"
    }
}

/// The 3-page sheet after a training (mock v7 §5): pick variants → edit each → save the training as a template.
struct SaveFlow: Equatable {
    enum Step: Equatable { case pick, edit(Int), template }
    var sessionId: String
    var diffs: [VariantDiff]
    var step: Step
    var picked: Set<String> = []
    var drafts: [VariantSaveDraft] = []
    var replacing: [String: String] = [:]
    var template: SessionTemplateDraft
}

extension ISO8601DateFormatter {
    /// 「2026-12-05T18:00:00+08:00」 in the device's time zone.
    static let local: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.timeZone = .current; f.formatOptions = [.withInternetDateTime]; return f }()
}

/// 饮食「保存…」: step 0 pick (单餐 / 整天, which meals; a week: logged only or all), step 1 change the details.
struct DietSaveFlow: Equatable {
    var kind: DietTemplateKind
    var date: String                   // the day, or the week's Monday
    var picked: Set<String>
    var onlyLogged = true
    var step = 0
    var draft: DietTemplateDraft?
}

enum ApplyAction: Equatable {
    case day(String, String)                   // template, date
    case week(String, String)                  // template, Monday
    case meal(String, String, MealSession)     // template, date, meal
    case macroWeek(String, String)             // template, Monday
}

struct ApplyAsk: Equatable {
    var title: String
    var note: String
    var action: ApplyAction
}

/// Mine → 模板: the template being changed.
enum TemplateEdit: Equatable {
    case session(SessionTemplateDraft)
    case diet(DietTemplateDraft)
    case macroWeek(String)
}

/// The Train page (GET /v1/health/pages/train).
struct TrainPage: Decodable, Equatable {
    struct WeekSummary: Decodable, Equatable { var sessions: Int; var minutes: Int }
    var today: String
    var window: CalendarWindow
    var todayCard: TodayCard
    var cells: [DayCell]
    var header: DayHeader
    var sessions: [SessionCard]
    var emptyDay: String
    var weekSummary: WeekSummary
}

/// The Diet page (GET /v1/health/pages/diet).
struct DietPage: Decodable, Equatable {
    struct ClearText: Decodable, Equatable { var title: String; var message: String }
    var today: String
    var window: CalendarWindow
    var hasPlan: Bool
    var intake: IntakeCard
    var cards: [MealCard]
    var cells: [DayCell]
    var clearText: ClearText?
    var canSaveWeek: Bool
}

/// Mine → 模板, 新建训练 → 用保存的训练, 目标 → 保存过的周.
struct TemplatesPage: Equatable {
    var rows: TemplateRows
    var sessionCards: [TemplateCard]
    var macroWeekCards: [MacroWeekCard]
}

/// `GET /v1/health/days/overwrite-note`: which planned days adding a saved plan would replace (nil: none).
struct OverwriteNote: Decodable { var note: String? }

/// The exported file, ready for the share sheet, and the preview lines.
struct ExportedFile { var url: URL; var summary: [(String, String)] }

/// `result` of `POST /v1/health/import`.
struct ImportAnswer: Decodable { var preview: ImportReview }

/// The backend's import preview (`result.preview`): what would be added / replaced.
struct ImportReview: Decodable, Equatable {
    struct List: Decodable, Equatable { var added: [String]; var addedNames: [String]; var conflicts: [String] }
    struct Diff: Decodable, Equatable {
        var categories: List; var exercises: List; var supersets: List; var ingredients: List
        var conflictNames: [String]; var addedCount: Int; var conflictCount: Int
    }
    struct Target: Decodable, Equatable { var app: Macro?; var file: Macro; var applies: Bool }
    struct Manual: Decodable, Equatable { var text: String }
    struct Named: Decodable, Equatable { var name: String }
    /// Only how many there are.
    struct Many: Decodable, Equatable {
        var count: Int
        init(from d: Decoder) throws { var c = try d.unkeyedContainer(); var n = 0
            while !c.isAtEnd { _ = try c.decode(Skip.self); n += 1 }; count = n }
        struct Skip: Decodable { init(from d: Decoder) throws {} }
    }
    var type: String
    var diff: Diff
    var sessions: Many; var workouts: Many; var meals: Many; var dailyTargets: Many
    var days: [String]
    var ignoredCount: Int
    var replacedDays: [String]
    var macroTarget: Target?
    var newMealTypes: [Named]
    var manualEdits: Manual?
    var total: Int
    var isEmpty: Bool
    var isPlan: Bool { type == "prp_plan" }
}
