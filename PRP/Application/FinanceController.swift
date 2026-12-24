import Foundation
import SwiftUI
import FinanceModel
import FinanceDomain
import FinanceStore
import HealthDomain

/// Finance area state for the UI (钱袋 + 家当). Rules live in Packages/PRPFinance; this class loads, calls them
/// and saves their change sets.
@MainActor
final class FinanceController: ObservableObject {
    @Published private(set) var state = FinanceState()
    @Published private(set) var today: String
    @Published var toast: String?
    @Published var error: String?
    @Published var dialog: FinanceDialog?
    @Published var accountsTab = AccountsTab.net
    /// The open 记一笔 panel (nil = closed).
    @Published var record: EntryDraft?
    /// Keypad typing what the account was really charged (only when the currencies differ).
    @Published var actualMode = false
    @Published var actualText = "0"
    /// 「＋ 新增账户」 from the panel: the new account becomes the panel's account.
    var pickNewAccount = false
    /// 选物品 / 填写物品 for the open panel.
    @Published var pickSel: [String] = []
    @Published var pickArea = AreaId.fridge
    @Published var lineCards: [LineCard] = []
    /// Health ingredients (read only) for 「链接 Health 食材」.
    var ingredients: () -> [(id: String, name: String)] = { [] }
    /// The panel is open but there is no account yet (「还没有账户」).
    @Published var recordShowsEmpty = false
    /// 首页 tab, 账单 search / filters, 统计 scope and period, the Export page.
    @Published var homeTab = WalletHomeTab.budgets
    @Published var billQuery = BillQuery()
    @Published var statsScope = AccountScope.all
    @Published var statsPeriod = StatsPeriod.month
    @Published var exportFlow: FinanceExportFlow?
    /// 家当: the page shown (no bottom bar; 「‹ 家当」「‹ 冰箱」 go back), the area tab, the open settlement.
    @Published var stockScreen = StockScreen.home
    /// 家当 区域 ⚙ and the 「新区域 / 编辑区域」 dialog (mock v6, 2026-11-29).
    @Published var areasOpen = false
    @Published var areaForm: AreaDraft?
    @Published var stockTab = StockKind.qty
    @Published var settleCutoff: String?
    @Published var settleRows: [SettleRow] = []
    /// Health's logged meals and frozen-prep batches (read only) for 结算.
    var healthFeed: () -> SettleInput = { SettleInput(meals: [], batches: []) }

    let store: FinanceStore
    private let fixedToday: String?
    private var toastTask: Task<Void, Never>?

    init(store: FinanceStore, fixedToday: String? = nil) {
        self.store = store
        self.fixedToday = fixedToday
        today = fixedToday ?? HealthDate.today()
    }

    /// First launch writes PRP_finance_seed.json only (no accounts, entries, budgets or quantities).
    func load() throws {
        if try !store.isSeeded(), let url = Bundle.main.url(forResource: "PRP_finance_seed", withExtension: "json") {
            try store.apply(FinanceSeed.changes(Data(contentsOf: url), today: today, now: now()))
            try store.markSeeded(at: now())
        }
        state = try store.loadState()
    }

    func refreshToday() {
        guard fixedToday == nil else { return }
        today = HealthDate.today()
    }

    func now() -> String {
        let f = ISO8601DateFormatter(); f.timeZone = .current; f.formatOptions = [.withInternetDateTime]
        return f.string(from: Date())
    }

    static func newId(_ prefix: String) -> String { "\(prefix)_\(Int(Date().timeIntervalSince1970 * 1000))" }

    func show(_ m: String) {
        toast = m
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    @discardableResult
    func commit(_ c: FinanceChanges, toast: String? = nil) -> Bool {
        do { try store.apply(c); state = try store.loadState() }
        catch { self.error = "保存失败：\(error.localizedDescription)"; return false }
        if let toast { show(toast) }
        return true
    }

    @discardableResult
    func commit(_ r: Result<FinanceChanges, FinanceError>, toast: String? = nil) -> Bool {
        switch r {
        case .success(let c): return commit(c, toast: toast)
        case .failure(let e): show(e.message); return false
        }
    }

    // MARK: home tile

    var display: String { state.settings.displayCurrency }

    func money(_ v: Decimal, _ code: String? = nil, decimals: Int = 2) -> String {
        MoneyText.text(v, code ?? display, state: state, decimals: decimals)
    }

    /// Home 钱袋: this month's spending (display currency) and the number of entries.
    var monthSummary: (spent: Decimal, count: Int) {
        let m = Periods.month(of: today)
        return (Budgets.spent(state: state, in: m), state.entries.filter { m.contains($0.date) }.count)
    }

    // MARK: settings

    func setDisplay(_ code: String) {
        if commit(CurrencyRules.setDisplay(code), toast: "已切换为 \(state.currency(code)?.name ?? code) 显示") { dialog = nil }
    }

    func addCurrency(code: String, name: String, symbol: String, rate: Decimal?) -> Bool {
        let c = code.uppercased()
        return commit(CurrencyRules.add(code: code, name: name, symbol: symbol, rate: rate, state: state, now: now()),
                      toast: "已添加 \(c) · 1 \(c) = \(rate.map { "\($0)" } ?? "") CNY")
    }

    func saveRates(_ r: [String: Decimal?]) -> Bool {
        commit(CurrencyRules.setRates(r, state: state, now: now()), toast: "汇率已更新")
    }

    func deleteCurrency(_ code: String) { commit(CurrencyRules.delete(code, state: state), toast: "已删除 \(code)") }

    func addCategory(_ name: String, icon: String, direction: CategoryDirection) -> Bool {
        commit(CategoryRules.add(name: name, icon: icon, direction: direction, state: state, newId: Self.newId("cat")),
               toast: "已添加「\(name.trimmingCharacters(in: .whitespaces))」")
    }

    /// Returns the button text for a second tap, or nil when done / refused.
    func deleteCategory(_ id: String, confirmed: Bool) -> String? {
        let name = CategoryRules.name(id, state: state)
        switch CategoryRules.delete(id, confirmed: confirmed, state: state) {
        case .done(let c): commit(c, toast: "已删除「\(name)」"); return nil
        case .confirm(let text): return text
        case .refused(let m): show(m); return nil
        }
    }

    func saveBudget(_ values: [String: Decimal?]) -> Bool {
        guard commit(BudgetRules.save(values, state: state)) else { return false }
        show("预算已更新 · " + BudgetRules.summary(state: state))
        return true
    }

    // MARK: accounts

    func saveAccount(_ d: AccountDraft) -> Bool {
        let isNew = d.existingIds.isEmpty
        let base = Self.newId("acc")
        let ok = commit(AccountRules.save(d, state: state, newId: { "\(base)_\($0)" }),
                        toast: isNew ? "已添加「\(d.institution.trimmingCharacters(in: .whitespaces))」· \(d.balances.keys.sorted().joined(separator: " / "))" : "账户已更新")
        if ok && isNew && pickNewAccount {
            let card = AccountRules.cards(state: state).first { $0.accounts.contains { $0.id.hasPrefix(base) } }
            if let id = card?.accounts.first?.id {
                if let x = record { record = Recording.pickAccount(id, x, state: state) }
                else { record = Recording.newDraft(state: state, today: today).map { Recording.pickAccount(id, $0, state: state) } }
                actualMode = false
                recordShowsEmpty = false
            }
        }
        if ok { pickNewAccount = false }
        return ok
    }

    /// Returns the button text for a second tap, or nil.
    func deleteAccount(_ ids: [String], confirmed: Bool) -> String? {
        switch AccountRules.delete(ids, confirmed: confirmed, state: state) {
        case .done(let c): if commit(c, toast: "账户已删除") { dialog = nil }; return nil
        case .confirm(let t): return t
        case .refused(let m): show(m); return nil
        }
    }
}

// MARK: 记一笔

extension FinanceController {
    var recordOpen: Bool { record != nil || recordShowsEmpty }

    func openRecord(account: String? = nil) {
        refreshToday()
        var x = record ?? Recording.newDraft(state: state, today: today)
        if let account, let y = x { x = Recording.pickAccount(account, y, state: state) }
        record = x
        recordShowsEmpty = x == nil
        actualMode = false; actualText = "0"
    }

    func closeRecord() {
        record = nil; recordShowsEmpty = false; actualMode = false; actualText = "0"
        if [.accountPicker, .datePicker, .itemPicker, .lineForm].contains(dialog) { dialog = nil }
        pickSel = []; lineCards = []
    }

    func editRecord(_ f: (EntryDraft) -> EntryDraft) { if let x = record { record = f(x) } }

    func switchRecordCurrency(_ code: String) {
        guard let x = record else { return }
        let r = Recording.switchCurrency(code, x, state: state)
        record = r.draft; actualMode = false; actualText = "0"
        if let t = r.toast { show(t) }
    }

    func pickRecordAccount(_ id: String) {
        editRecord { Recording.pickAccount(id, $0, state: state) }
        actualMode = false; actualText = "0"; dialog = nil
    }

    func setActualMode(_ on: Bool) {
        actualMode = on
        if on, let x = record, x.actualAccountAmount == nil { actualText = "0" }
    }

    func recordKey(_ k: String) {
        guard let x = record else { return }
        switch k {
        case "取消": closeRecord()
        case "完成", "再记": saveRecord(again: k == "再记")
        default:
            if actualMode {
                actualText = Recording.pressText(k, actualText)
                let v = Decimal(string: actualText) ?? 0
                var y = x; y.actualAccountAmount = v > 0 ? v : nil; record = y
            } else {
                record = Recording.press(k, x)
            }
        }
    }

    func saveRecord(again: Bool) {
        guard let x = record else { return }
        refreshToday()
        var iso = now()
        if fixedToday != nil, !iso.hasPrefix(today) { iso = today + iso.dropFirst(10) }     // UI tests pin the day
        let clock = RecordClock(date: String(iso.prefix(10)), time: String(iso.dropFirst(11).prefix(5)), iso: iso)
        switch Recording.save(x, state: state, clock: clock, id: Self.newId("tx")) {
        case .failure(let e):
            if let title = e.title { dialog = .notice(title, e.message) } else { show(e.message) }
        case .success(let r):
            let settled = (r.entry.lines ?? []).isEmpty ? nil : Settle.settledNote(r.entry.date, state: state)
            guard commit(r.changes, toast: r.toast + (settled.map { "\n\($0)" } ?? "")) else { return }
            if again { record = Recording.next(after: x, again: true, today: today) } else { closeRecord() }
            actualMode = false; actualText = "0"
            if let o = Recording.overBudget(r.entry, state: state) { dialog = .overBudget(o) }
        }
    }
}

// MARK: 物品行

extension FinanceController {
    func openItemPicker() {
        pickSel = []; lineCards = []
        if !ItemPicker.areas(state: state).contains(pickArea) { pickArea = ItemPicker.areas(state: state).first ?? .fridge }
        dialog = .itemPicker
    }

    func cancelLines() { pickSel = []; lineCards = []; dialog = nil }

    func fillLines() {
        lineCards = LineForm.cards(for: pickSel, keeping: lineCards)
        dialog = .lineForm
    }

    func addLinesToRecord() {
        guard let x = record else { return }
        switch LineForm.apply(lineCards, to: x, state: state) {
        case .success(let y): record = y; cancelLines()
        case .failure(let e): show(e.message)
        }
    }

    func addItem(_ d: ItemDraft) {
        let id = Self.newId("item")
        guard commit(ItemRules.add(d, state: state, newId: id), toast: "已添加「\(d.name.trimmingCharacters(in: .whitespaces))」") else { return }
        pickSel.append(id); pickArea = d.area
        dialog = .itemPicker
    }
}

// MARK: 家当

extension FinanceController {
    func openStock(_ screen: StockScreen) { refreshToday(); stockScreen = screen }

    // MARK: 家当 areas (mock v6)

    func saveArea(_ d: AreaDraft) {
        if commit(StockAreas.save(d, state: state, newId: { "area_\(Int(Date().timeIntervalSince1970 * 1000))" }),
                  toast: d.id == nil ? "已添加区域" : "已保存") { areaForm = nil }
    }

    func setAreaHidden(_ id: AreaId, _ hidden: Bool) { _ = commit(StockAreas.setHidden(id, hidden, state: state)) }

    func deleteArea(_ id: AreaId) {
        if commit(StockAreas.delete(id, state: state), toast: "区域已删除") {
            areaForm = nil
            if stockScreen == .area(id) { stockScreen = .home }
        }
    }

    func moveAreas(from: IndexSet, to: Int) {
        var ids = state.stockAreas.map(\.id)
        ids.move(fromOffsets: from, toOffset: to)
        _ = commit(StockAreas.reorder(ids, state: state))
    }

    func openArea(_ a: AreaId, tab: StockKind? = nil) {
        if let tab { stockTab = tab }
        openStock(.area(a))
    }

    var settleWindow: SettleWindow? { Settle.window(state: state, today: today) }

    func openSettle() {
        refreshToday()
        guard let w = settleWindow else { show("已经结算到昨天了"); return }
        setCutoff(w.latest)
        stockScreen = .settle
    }

    /// Changing the cutoff rebuilds the rows.
    func setCutoff(_ d: String) {
        guard let w = settleWindow else { return }
        guard Settle.isValid(d, w) else { show("只能选 \(Settle.day(w.from)) 到 \(Settle.day(w.latest))"); return }
        settleCutoff = d
        settleRows = Settle.rows(state: state, health: healthFeed(), from: w.from, cutoff: d)
    }

    func cancelSettle() { settleCutoff = nil; settleRows = []; stockScreen = .home }

    func confirmSettle() {
        guard let w = settleWindow, let cut = settleCutoff else { return }
        let base = Self.newId("st")
        let r = Settle.apply(settleRows, state: state, from: w.from, cutoff: cut, settledAt: now(), newId: { "\(base)_\($0)" })
        guard commit(r.changes, toast: r.toast) else { return }
        settleCutoff = nil; settleRows = []; stockScreen = .home
    }

    func adjust(_ itemId: String, add: Bool, amount: String, note: String) {
        if commit(StockEdits.adjust(itemId, add: add, amount: amount, note: note, state: state, today: today, id: Self.newId("log")),
                  toast: add ? "已手动加" : "已手动扣") { dialog = nil }
    }

    func useAll(_ itemId: String) {
        if commit(StockEdits.useAll(itemId, state: state, today: today, id: Self.newId("log")), toast: "已全部用完") { dialog = nil }
    }

    func setSpecStatus(_ specId: String, _ st: StockStatus) {
        commit(StockEdits.setStatus(specId, st, state: state, today: today, id: Self.newId("log")))
    }

    func addSpec(_ itemId: String, name: String, brand: String, size: String, unit: SizeUnit, note: String) {
        if commit(StockEdits.addSpec(itemId, name: name, brand: brand, size: size, unit: unit, note: note, state: state, id: Self.newId("spec")),
                  toast: "已添加规格") { dialog = nil }
    }

    /// 「＋ 添加物品」 on 家当: then that area and tab.
    func addStockItem(_ d: ItemDraft) {
        guard commit(ItemRules.add(d, state: state, newId: Self.newId("item")), toast: "已添加「\(d.name.trimmingCharacters(in: .whitespaces))」") else { return }
        dialog = nil
        openArea(d.area, tab: d.kind)
    }

    func saveItemSettings(_ id: String, _ d: ItemDraft) {
        if commit(ItemRules.update(id, d, state: state), toast: "已保存") { dialog = nil }
    }

    /// Returns the text for a second tap, or nil.
    func deleteItem(_ id: String, confirmed: Bool) -> String? {
        let area = state.item(id)?.area
        switch ItemRules.delete(id, confirmed: confirmed, state: state) {
        case .done(let c):
            if commit(c, toast: "物品已删除") { dialog = nil; if let area { stockScreen = .area(area) } }
            return nil
        case .confirm(let t): return t
        case .refused(let m): show(m); return nil
        }
    }

    func ingredientName(_ id: String) -> String? { ingredients().first { $0.id == id }?.name }
}

// MARK: 账单 · 统计 · 导出

extension FinanceController {
    func setScope(_ scope: AccountScope, for ctx: ScopeContext) {
        switch ctx {
        case .bills: billQuery.scope = scope
        case .stats: statsScope = scope
        }
        dialog = nil
    }

    /// 「看分析」 in an account: 统计 for that card.
    func analyse(card id: String) {
        statsScope = .card(id)
        dialog = nil
    }

    /// Returns the button text for a second tap, or nil when done.
    func deleteEntry(_ id: String, confirmed: Bool) -> String? {
        let e = state.entries.first { $0.id == id }
        let note = e.flatMap { ($0.lines ?? []).isEmpty ? nil : Settle.settledNote($0.date, state: state) }
        switch Bills.delete(id, confirmed: confirmed, state: state) {
        case .done(let c): if commit(c, toast: "账单已删除" + (note.map { "\n\($0)" } ?? "")) { dialog = nil }; return nil
        case .confirm(let t): return t
        case .refused(let m): show(m); return nil
        }
    }

    func startExport(returnTab: String) { refreshToday(); exportFlow = FinanceExportFlow(today: today, returnTab: returnTab) }

    func exportPreview(_ f: FinanceExportFlow) -> ExportPreview {
        FinanceExport.preview(f.content, state: state, from: f.from, to: f.to, today: today)
    }

    /// Writes the file to the temporary folder for the share sheet.
    func exportFile(_ f: FinanceExportFlow) -> URL? {
        let name = FinanceExport.fileName(f.content, f.format, from: f.from, to: f.to, today: today)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            let data: Data
            switch (f.content, f.format) {
            case (.bills, .csv): data = Data(FinanceExport.billsCSV(state: state, from: f.from, to: f.to, today: today).utf8)
            case (.report, .csv): data = Data(FinanceExport.reportCSV(state: state, from: f.from, to: f.to, today: today).utf8)
            case (.bills, .json): data = try FinanceExport.billsJSON(state: state, from: f.from, to: f.to, today: today, exportedAt: now())
            case (.report, .json): data = try FinanceExport.reportJSON(state: state, from: f.from, to: f.to, today: today, exportedAt: now())
            }
            try data.write(to: url, options: .atomic)
            return url
        } catch { self.error = "导出失败：\(error.localizedDescription)"; return nil }
    }
}

enum AccountsTab: String, CaseIterable { case net = "净资产", accounts = "账户", settings = "设置" }

enum FinanceDialog: Equatable {
    case displayCurrency
    case categories
    case rates
    case budget
    case accountForm(String?)        // card id; nil = 添加账户
    case accountDetail(String)
    case accountPicker
    case datePicker
    case overBudget(OverBudget)
    case notice(String, String)       // title, message (「还不能完成」)
    case itemPicker
    case lineForm
    case itemForm(AreaId)             // 「＋ 新物品」 from 选物品
    case scopePicker(ScopeContext)
    case billFilter
    case billDetail(String)           // entry id
    case stockItemForm(String?)       // 家当: nil = ＋ 添加物品, else 物品设置
    case adjust(String, add: Bool)    // − 手动扣 / ＋ 手动加
    case addSpec(String)
}

enum StockScreen: Hashable { case home, area(AreaId), item(String), settle }

enum ScopeContext: Equatable { case bills, stats }
enum WalletHomeTab: String, CaseIterable { case budgets = "分类预算", recent = "最近账单" }

/// The Finance Export page (Spec 导出): dates → 内容 → 格式, with a preview.
struct FinanceExportFlow: Equatable {
    var preset: ExportPreset? = .month          // nil = 自定义
    var from: String?
    var to: String?
    var content = ExportContent.bills
    var format = ExportFormat.csv
    /// Where 「‹」 goes back to (Home or 账户 → 设置).
    var returnTab: String
    init(today: String, returnTab: String) { self.returnTab = returnTab; setPreset(.month, today: today) }
    mutating func setPreset(_ p: ExportPreset, today: String) { preset = p; let r = p.range(today: today); from = r.from; to = r.to }
}

/// Shell routes of the Finance area.
enum FinanceRoute {
    static let walletTabs = ["fin.home", "fin.stats", "fin.bills", "fin.accounts"]
    static let stock = "stock"
    static let export = "FinExport"
}
