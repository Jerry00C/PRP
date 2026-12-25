import Foundation
import SwiftUI
import HealthModel
import HealthDomain
import HealthCloud
import CloudCore
import FinanceStore
import FinanceDomain
import WidgetModel
import AccountDomain
import AccountClient

@MainActor
final class AppModel: ObservableObject {
    @Published var ready = false
    @Published var error: String?
    /// The App colours: today's latest 一念 mood (a mood the user added → calm).
    @Published var mood: Mood = .calm
    @Published var tab = "Home"
    @Published var busy = false
    @Published var health: HealthController?
    @Published var finance: FinanceController?
    @Published var mind: MindController?
    /// AI 提议 → 待确认 (2026-12-25).
    @Published var proposals: ProposalsController?
    /// 账号 (Supabase, mock v8). Created before the databases so the login page can show at once.
    @Published var account: AccountController?
    /// Health / 一念 could not be loaded (shown with 重试).
    @Published var dataError: String?
    /// Whose Health / 一念 is open.
    private var openedFor: String?
    private var accountService: AccountService?
    private var fixedToday: String?
    private var uiTestID: String?
    private var databaseURL: URL?
    /// 钱袋 and 家当 are not in the first release (2026-12-18): hidden on Home, their tabs and links unused. UI tests
    /// (`--ui-test-id`) still show them so their tests keep running.
    var showsFinance: Bool { uiTestID != nil }
    var database: DatabaseStore?
    var profile: ProfileID?
    var home: HomeService?
    var profiles: ProfileRepository?
    private var writeTask: Task<Void, Never>?
    /// The home-screen widget's data (App Group).
    let widgetSync = WidgetSync()
    /// A prp:// link waiting for login (README §2 deep links).
    var pendingLink: DeepLink?
    /// The App colour set: today's latest 一念 mood's (from the backend's 一念 screen).
    @Published var themeId = "calm"
    var theme: Theme { Theme(palette: themeId) }

    func bootstrap() async {
        guard !ready else { return }
        do {
            let url: URL
            let args = ProcessInfo.processInfo.arguments
            #if DEBUG
            if let i = args.firstIndex(of: "--ui-test-id"), args.count > i + 1 {
                let testID = args[i + 1]
                url = try DatabaseStore.applicationURL().deletingLastPathComponent().appendingPathComponent("ui-tests/\(testID).sqlite")
            } else { url = try DatabaseStore.applicationURL() }
            #else
            url = try DatabaseStore.applicationURL()
            #endif
            if account == nil {
                let service = Self.accountService(args)
                accountService = service
                account = AccountController(service: service)
            }
            let db = try DatabaseStore(url: url)
            database = db; let repo = ProfileRepository(database: db); profiles = repo
            let id = try await repo.createIfNeeded(timezone: .current); profile = id
            let service = HomeService(database: db, profile: id, clock: SystemClock(), timezone: .current); home = service
            let settings = try await repo.settings(profile: id)
            tab = (["Home", "Train", "Diet", "Mine", "Mind", FinanceRoute.stock] + FinanceRoute.walletTabs).contains(settings["tab"] ?? "") ? settings["tab"]! : "Home"
            #if DEBUG
            if let i = args.firstIndex(of: "--ui-today"), args.count > i + 1, HealthDate.isValid(args[i + 1]) { fixedToday = args[i + 1] }
            if let i = args.firstIndex(of: "--ui-test-id"), args.count > i + 1 { uiTestID = args[i + 1] }
            #endif
            databaseURL = url
            if !showsFinance, tab == FinanceRoute.stock || FinanceRoute.walletTabs.contains(tab) { tab = "Home" }
            if uiTestID == nil { Self.removeLocalHealthAndMind(url) }
            let f = FinanceController(store: try FinanceStore(path: url.deletingPathExtension().path + "-finance.sqlite"), fixedToday: fixedToday)
            f.ingredients = { [weak self] in self?.health?.state.ingredients.map { (id: $0.id, name: $0.name) } ?? [] }   // read only
            f.healthFeed = { [weak self] in SettleInput(meals: self?.health?.state.meals ?? [], batches: []) }   // read only
            try f.load()
            finance = f
            ready = true; error = nil
        } catch { self.error = error.localizedDescription }
    }

    /// Health and 一念 for the signed-in account, from the cloud; nil (signed out) closes them. The phone keeps only
    /// the training draft (per account).
    func openUser(_ userId: String?, force: Bool = false) async {
        guard ready else { return }
        if userId == openedFor, health != nil, !force { return }
        health = nil; mind = nil; proposals = nil; openedFor = userId; dataError = nil
        guard let userId else { return }
        let api = itemsAPI()
        do {
            let h = HealthController(rows: api, api: backendAPI(), draft: try DraftFile.forAccount(uiTestID ?? userId), fixedToday: fixedToday)
            h.asksNotificationPermission = uiTestID == nil
            let m = MindController(api: backendAPI())
            let signOut: () -> Void = { [weak self] in Task { await self?.account?.signOut() } }
            h.onSignedOut = signOut; m.onSignedOut = signOut
            m.onTodayMood = { [weak self] id, theme in
                self?.mood = Mood(rawValue: id ?? "") ?? .calm                               // the widget knows the 5 built-in sets
                self?.themeId = theme
            }
            try await h.load()
            try await m.load()
            guard openedFor == userId else { return }
            let p = ProposalsController(api: backendAPI())
            p.onSignedOut = signOut
            p.onApproved = { [weak h, weak m] area in if area == "mind" { await m?.reload() } else { await h?.reload() } }
            proposals = p; health = h; mind = m
            Task { await p.load(quiet: true) }
            if let finance { widgetSync.start(app: self, health: h, finance: finance) }
            applyPendingLink()
        } catch {
            guard openedFor == userId else { return }
            if (error as? CloudError) == .signedOut { await account?.signOut(); return }
            dataError = (error as? CloudError)?.message ?? error.localizedDescription
        }
    }

    /// The PRP backend (PRP_API_URL in .env): every rule and computed value of Health and 一念.
    private func backendAPI() -> API {
        let box = ServiceBox(service: accountService)
        return API(url: URL(string: SupabaseEnv.apiURL).flatMap { SupabaseEnv.apiURL.isEmpty ? nil : $0 } ?? URL(string: "https://invalid.local")!,
                   token: { try await box.token() })
    }

    /// The PRP backend (when `PRP_API_URL` is set in .env), else Supabase directly; in UI tests a file per test id
    /// (it survives relaunches like the cloud).
    private func itemsAPI() -> ItemsAPI {
        if let uiTestID, let base = databaseURL {
            return FileItems(url: base.deletingLastPathComponent().appendingPathComponent("\(uiTestID)-cloud.json"))
        }
        let box = ServiceBox(service: accountService)
        if let api = URL(string: SupabaseEnv.apiURL), !SupabaseEnv.apiURL.isEmpty {
            return BackendItems(url: api, token: { try await box.token() })
        }
        return SupabaseItems(url: URL(string: SupabaseEnv.url) ?? URL(string: "https://invalid.local")!, anonKey: SupabaseEnv.anonKey,
                             token: { try await box.token() })
    }

    /// Health and 一念 no longer live on the phone (2026-12-18): their old SQLite files are deleted, no data is moved.
    static func removeLocalHealthAndMind(_ url: URL) {
        let base = url.deletingPathExtension().path
        for name in ["-health.sqlite", "-mind.sqlite"] {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: base + name + suffix) }
        }
    }

    /// The real Supabase backend, or in UI tests (`--ui-test-id`) an in-memory one: signed in as 「测试」 unless
    /// `--ui-signed-out`; the invite code PRP-TEST-01 works once.
    static func accountService(_ args: [String]) -> AccountService {
        #if DEBUG
        if args.contains("--ui-test-id") {
            return FakeAccount(store: MemoryAccountStore(), codes: ["PRP-TEST-01"],
                               signedInAs: args.contains("--ui-signed-out") ? nil : "测试")
        }
        #endif
        let config = URL(string: SupabaseEnv.url).flatMap { u in SupabaseEnv.anonKey.isEmpty ? nil : AccountConfig(url: u, anonKey: SupabaseEnv.anonKey) }
        return SupabaseAccount(config: config, store: AccountKeychain())
    }

    /// Widget links: prp://health/session/<id>, prp://health/diet/today, prp://health/train, prp://finance.
    /// While signed out they wait; after login they are followed.
    func open(_ url: URL) {
        guard let link = DeepLink(url: url) else { return }
        pendingLink = link
        applyPendingLink()
    }

    func applyPendingLink() {
        guard ready, account?.session != nil, let link = pendingLink, let health, let finance else { return }
        pendingLink = nil
        importExportClosed()
        finance.closeRecord(); finance.dialog = nil
        switch link {
        case .session(let id):
            selectTab("Train")
            if let s = health.state.session(id), s.status != .done, s.date == health.today, s.type != .yoga {
                health.start(id)                                    // into that session's training (resumes if it is running)
            } else {
                health.backToToday()
                if let s = health.state.session(id) { health.select(s.date) }   // yoga: its card (open / 记录) on Train
            }
        case .train:
            selectTab("Train"); health.backToToday()
        case .dietToday:
            selectTab("Diet"); health.dietBackToToday()
        case .finance:
            selectTab(showsFinance ? "fin.home" : "Home")
        }
    }

    private func importExportClosed() {
        health?.importFlow = nil; health?.exportFlow = nil; finance?.exportFlow = nil
    }

    /// Home mood row (一念): records the mood now and opens the sheet for a line.
    func recordMood(_ id: String) { mind?.quickRecord(id) }
    func selectTab(_ value: String) {
        enqueue { [self] in
            if let profile { try await profiles?.set("tab", value: value, profile: profile) }
            if value == "Home" { mind?.refreshToday() }
            tab = value
        }
    }
    /// Import is a full page inside the shell; it is not persisted as the tab.
    func openImport() { health?.startImport(); tab = "Import" }
    func closeImport() { health?.importFlow = nil; tab = "Home" }
    func openExport() { health?.startExport(); tab = "Export" }
    func closeExport() { health?.exportFlow = nil; finance?.exportFlow = nil; tab = "Home" }
    /// 钱袋 Export (from the Home tile or 账户 → 设置); back returns where it came from. Not persisted as the tab.
    func openFinanceExport(from back: String) { finance?.startExport(returnTab: back); tab = FinanceRoute.export }
    func closeFinanceExport() { let back = finance?.exportFlow?.returnTab ?? "Home"; finance?.exportFlow = nil; tab = back }
    func enqueue(_ operation: @escaping @MainActor () async throws -> Void) {
        let previous = writeTask
        writeTask = Task { [weak self] in
            await previous?.value
            self?.busy = true
            do { try await operation() } catch { self?.error = error.localizedDescription }
            self?.busy = false
        }
    }
}

/// Hands the account's token to the data calls.
private struct ServiceBox: @unchecked Sendable {
    let service: AccountService?
    @MainActor func token() async throws -> String {
        guard let service else { throw CloudError.signedOut }
        do { return try await service.accessToken() }
        catch AccountError.signedOut { throw CloudError.signedOut }
        catch AccountError.network { throw CloudError.network }
    }
}

/// Health area tabs (Spec: Train · Diet · Mine; Body is out of scope). Home and Import have no tab bar.
let healthTabs = ["Train", "Diet", "Mine"]
