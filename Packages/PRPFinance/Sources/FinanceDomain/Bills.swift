import Foundation
import FinanceModel
import HealthDomain

// MARK: - 账户范围 (账单「账户范围 ▾」and 统计)

/// 全部账户 → a card (one bank / cash, all its currencies) → one currency account.
public enum AccountScope: Hashable, Sendable {
    case all
    case card(String)          // AccountCard.id
    case account(String)       // Account.id
}

public struct ScopeOption: Equatable, Sendable, Identifiable {
    public var id: String { "\(scope)" }
    public var scope: AccountScope
    public var icon: String
    public var title: String
    public var subtitle: String
    public var indented: Bool
}

public enum Scope {
    /// The accounts a scope covers (nil = all, including deleted ones).
    public static func accountIds(_ scope: AccountScope, state: FinanceState) -> Set<String>? {
        switch scope {
        case .all: return nil
        case .card(let id): return Set(AccountRules.cards(state: state).first { $0.id == id }?.accounts.map(\.id) ?? [])
        case .account(let id): return [id]
        }
    }

    public static func contains(_ e: Entry, _ scope: AccountScope, state: FinanceState) -> Bool {
        accountIds(scope, state: state).map { $0.contains(e.accountId) } ?? true
    }

    /// The one account a scope means: an account, or a card that has only one (statistics then use its currency).
    public static func singleAccount(_ scope: AccountScope, state: FinanceState) -> Account? {
        switch scope {
        case .all: return nil
        case .account(let id): return state.account(id)
        case .card(let id):
            let accs = AccountRules.cards(state: state).first { $0.id == id }?.accounts ?? []
            return accs.count == 1 ? accs[0] : nil
        }
    }

    public static func label(_ scope: AccountScope, state: FinanceState) -> String {
        switch scope {
        case .all: return "全部账户"
        case .card(let id): return AccountRules.cards(state: state).first { $0.id == id }?.institution ?? "全部账户"
        case .account(let id): return Bills.accountName(id, state: state)
        }
    }

    public static func icon(_ scope: AccountScope, state: FinanceState) -> String {
        switch scope {
        case .all: return "🏦"
        case .card(let id): return AccountRules.cards(state: state).first { $0.id == id }.map { AccountRules.typeIcon($0.type) } ?? "🏦"
        case .account(let id): return state.account(id).map { AccountRules.typeIcon($0.accountType) } ?? "🏦"
        }
    }

    /// The picker: 全部账户, each card, and under a card with several currencies each currency account (indented).
    public static func options(state: FinanceState) -> [ScopeOption] {
        var out = [ScopeOption(scope: .all, icon: "🏦", title: "全部账户", subtitle: "所有银行和现金", indented: false)]
        for c in AccountRules.cards(state: state) {
            let many = c.accounts.count > 1
            let what = many ? "这家的全部币种" : c.accounts[0].currency
            out.append(ScopeOption(scope: .card(c.id), icon: AccountRules.typeIcon(c.type), title: c.institution,
                                   subtitle: c.name.map { "\($0) · \(what)" } ?? what, indented: false))
            if many {
                for a in c.accounts {
                    out.append(ScopeOption(scope: .account(a.id), icon: CurrencyRules.flag(a.currency), title: "\(a.currency) 账户",
                                           subtitle: "只看这个币种账户", indented: true))
                }
            }
        }
        return out
    }

    /// A scope whose card or account is gone falls back to 全部账户.
    public static func valid(_ scope: AccountScope, state: FinanceState) -> AccountScope {
        switch scope {
        case .all: return .all
        case .card(let id): return AccountRules.cards(state: state).contains { $0.id == id } ? scope : .all
        case .account(let id): return state.account(id) != nil ? scope : .all
        }
    }
}

// MARK: - 账单

public enum BillPeriod: String, CaseIterable, Sendable {
    case week, month, lastMonth, last3Months, all, custom
    public var title: String {
        switch self {
        case .week: "本周"; case .month: "本月"; case .lastMonth: "上月"; case .last3Months: "近 3 个月"; case .all: "全部"; case .custom: "自定义"
        }
    }
}

public struct BillQuery: Equatable, Sendable {
    public var text: String
    public var period: BillPeriod
    public var from: String?             // 自定义
    public var to: String?
    public var direction: CategoryDirection?      // nil = 全部
    /// Picked categories by name (an archived category keeps its name; 「其他」 covers both directions).
    public var categoryNames: [String]
    public var scope: AccountScope
    public init(text: String = "", period: BillPeriod = .month, from: String? = nil, to: String? = nil,
                direction: CategoryDirection? = nil, categoryNames: [String] = [], scope: AccountScope = .all) {
        self.text = text; self.period = period; self.from = from; self.to = to; self.direction = direction
        self.categoryNames = categoryNames; self.scope = scope
    }
}

public struct BillRow: Equatable, Sendable, Identifiable {
    public var id: String
    public var icon: String
    public var title: String
    public var subtitle: String
    public var amount: String             // transaction currency, signed
    public var accountAmount: String?     // 「计入 -¥420.08」 when the account's currency differs
    public var income: Bool
}

public struct BillDay: Equatable, Sendable {
    public var date: String
    public var title: String              // 「11月18日 · 周三」
    public var spentText: String          // 「支出 ¥x」 of the rows shown
    public var rows: [BillRow]
}

public struct BillList: Equatable, Sendable {
    public var count: Int
    public var expense: Decimal           // display currency
    public var income: Decimal
    public var days: [BillDay]
    public var truncated: Bool            // more than 300
}

public struct LabeledValue: Equatable, Sendable {
    public var label: String
    public var value: String
    public init(_ label: String, _ value: String) { self.label = label; self.value = value }
}

public struct BillDetail: Equatable, Sendable {
    public var title: String
    public var direction: String
    public var amount: String
    public var income: Bool
    public var rows: [LabeledValue]
}

public enum Bills {
    public static let limit = 300
    static let open = FinanceRange(from: "0000-01-01", to: "9999-12-31")

    /// Newest first.
    public static func sorted(_ entries: [Entry]) -> [Entry] {
        entries.sorted { ($0.occurredAt, $0.id) > ($1.occurredAt, $1.id) }
    }

    public static func range(_ q: BillQuery, today: String) -> FinanceRange {
        switch q.period {
        case .week: return Periods.week(of: today)
        case .month: return Periods.month(of: today)
        case .lastMonth: return Periods.month(of: HealthDate.adding(-1, to: Periods.month(of: today).from))
        case .last3Months: return FinanceRange(from: HealthDate.adding(-89, to: today), to: today)
        case .all: return open
        case .custom:
            var a = q.from ?? open.from, b = q.to ?? open.to
            if a > b { swap(&a, &b) }
            return FinanceRange(from: a, to: b)
        }
    }

    /// 「星展银行 DBS · SGD」.
    public static func accountName(_ id: String, state: FinanceState) -> String {
        state.account(id).map { "\($0.institution) · \($0.currency)" } ?? "已删除账户"
    }

    /// Search: 备注、分类、物品名、规格 (any case).
    public static func matches(_ e: Entry, text: String, state: FinanceState) -> Bool {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        if (e.note ?? "").lowercased().contains(q) { return true }
        if CategoryRules.name(e.categoryId, state: state).lowercased().contains(q) { return true }
        return (e.lines ?? []).contains {
            (state.item($0.itemId)?.name ?? "").lowercased().contains(q) || ($0.spec ?? "").lowercased().contains(q)
        }
    }

    public static func filtered(_ q: BillQuery, state: FinanceState, today: String) -> [Entry] {
        let r = range(q, today: today)
        let ids = Scope.accountIds(q.scope, state: state)
        return sorted(state.entries.filter { e in
            r.contains(e.date)
                && (q.direction == nil || e.direction.rawValue == q.direction!.rawValue)
                && (q.categoryNames.isEmpty || q.categoryNames.contains(CategoryRules.name(e.categoryId, state: state)))
                && (ids?.contains(e.accountId) ?? true)
                && matches(e, text: q.text, state: state)
        })
    }

    public static func list(_ q: BillQuery, state: FinanceState, today: String, limit: Int = limit) -> BillList {
        let all = filtered(q, state: state, today: today)
        return BillList(count: all.count, expense: total(all, .expense, state: state), income: total(all, .income, state: state),
                        days: days(Array(all.prefix(limit)), state: state, today: today), truncated: all.count > limit)
    }

    static func total(_ list: [Entry], _ d: EntryDirection, state: FinanceState) -> Decimal {
        list.filter { $0.direction == d }.reduce(0) { $0 + Rates.displayValue($1, state: state) }
    }

    /// 笔数 · 支出 · 收入 (display currency, whole units).
    public static func summaryText(_ l: BillList, state: FinanceState) -> [LabeledValue] {
        let c = state.settings.displayCurrency
        return [LabeledValue("笔数", "\(l.count)"),
                LabeledValue("支出", MoneyText.text(l.expense, c, state: state, decimals: 0)),
                LabeledValue("收入", MoneyText.text(l.income, c, state: state, decimals: 0))]
    }

    /// Grouped by day (already sorted newest first); the header's 支出 adds up only the rows shown (user, 2026-11-22).
    public static func days(_ entries: [Entry], state: FinanceState, today: String) -> [BillDay] {
        var out: [BillDay] = []
        for e in entries {
            if out.last?.date != e.date {
                let spent = total(entries.filter { $0.date == e.date }, .expense, state: state)
                out.append(BillDay(date: e.date, title: Recording.dateLabel(e.date, today: today),
                                   spentText: "支出 " + MoneyText.text(spent, state.settings.displayCurrency, state: state), rows: []))
            }
            out[out.count - 1].rows.append(row(e, state: state, today: today))
        }
        return out
    }

    static func time(_ e: Entry) -> String {
        let t = e.occurredAt.dropFirst(11).prefix(5)
        return t.count == 5 ? String(t) : ""
    }

    static func sign(_ e: Entry) -> String { e.direction == .income ? "+" : "-" }

    public static func row(_ e: Entry, state: FinanceState, today: String, showAccount: Bool = true) -> BillRow {
        let acc = state.account(e.accountId)
        let areas = Recording.areas(of: e, state: state).map { state.areaName($0) }.joined(separator: " + ")
        var parts = showAccount ? [accountName(e.accountId, state: state)]
            : [acc?.currency ?? e.currency, Recording.dateLabel(e.date, today: today)]
        parts.append(time(e))
        if !areas.isEmpty { parts.append(areas) }
        let note = (e.note ?? "").trimmingCharacters(in: .whitespaces)
        let other = acc.map { $0.currency != e.currency } ?? false
        return BillRow(id: e.id, icon: CategoryRules.icon(e.categoryId, state: state),
                       title: note.isEmpty ? CategoryRules.name(e.categoryId, state: state) : note,
                       subtitle: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                       amount: sign(e) + MoneyText.text(e.amount, e.currency, state: state),
                       accountAmount: other ? "计入 " + sign(e) + MoneyText.text(e.accountAmount, acc!.currency, state: state) : nil,
                       income: e.direction == .income)
    }

    /// 详情: 分类、账户、日期、计入账户、区域、每行物品.
    public static func detail(_ e: Entry, state: FinanceState, today: String) -> BillDetail {
        let acc = state.account(e.accountId)
        let note = (e.note ?? "").trimmingCharacters(in: .whitespaces)
        var rows = [LabeledValue("分类", CategoryRules.name(e.categoryId, state: state)),
                    LabeledValue("账户", accountName(e.accountId, state: state)),
                    LabeledValue("日期", [Recording.dateLabel(e.date, today: today), time(e)].filter { !$0.isEmpty }.joined(separator: " · "))]
        if let acc, acc.currency != e.currency {
            rows.append(LabeledValue("计入账户", sign(e) + MoneyText.text(e.accountAmount, acc.currency, state: state)))
        }
        let areas = Recording.areas(of: e, state: state)
        if !areas.isEmpty { rows.append(LabeledValue("区域", areas.map { state.areaName($0) }.joined(separator: " + "))) }
        for l in e.lines ?? [] {
            let it = state.item(l.itemId)
            var what = it?.kind == .qty ? l.qty.map { Restock.amountText($0, unit: it?.unit) } ?? "" : (l.spec ?? "")
            if let a = l.amount { what += (what.isEmpty ? "" : " · ") + MoneyText.text(a, e.currency, state: state) }
            rows.append(LabeledValue("· " + (it?.name ?? "已删除"), what))
        }
        return BillDetail(title: "\(CategoryRules.icon(e.categoryId, state: state)) \(note.isEmpty ? CategoryRules.name(e.categoryId, state: state) : note)",
                          direction: e.direction == .income ? "收入" : "支出",
                          amount: sign(e) + MoneyText.text(e.amount, e.currency, state: state), income: e.direction == .income, rows: rows)
    }

    /// 「删除账单」, then 「再点一次确认删除」.
    public static func delete(_ id: String, confirmed: Bool, state: FinanceState) -> DeleteResult {
        guard state.entries.contains(where: { $0.id == id }) else { return .refused("找不到这笔账单") }
        guard confirmed else { return .confirm("再点一次确认删除") }
        var c = FinanceChanges(); c.deleteEntryIds = [id]
        return .done(c)
    }

    // MARK: 筛选

    /// 收支 and 分类 each count once (the account scope has its own button).
    public static func filterCount(_ q: BillQuery) -> Int { (q.direction != nil ? 1 : 0) + (q.categoryNames.isEmpty ? 0 : 1) }

    public static func filterButton(_ q: BillQuery) -> String { filterCount(q) > 0 ? "筛选 · \(filterCount(q))" : "筛选" }

    /// 「清除筛选」 shows when 收支、分类 or 账户范围 is set.
    public static func hasFilter(_ q: BillQuery) -> Bool { filterCount(q) > 0 || q.scope != .all }

    public static func clearFilters(_ q: BillQuery) -> BillQuery {
        var q = q; q.direction = nil; q.categoryNames = []; q.scope = .all; return q
    }

    /// Category chips of the filter: 支出 then 收入 (by name, so 「其他」 appears once under 全部).
    public static func filterCategories(_ d: CategoryDirection?, state: FinanceState) -> [FinanceCategory] {
        var out: [FinanceCategory] = []
        let dirs: [CategoryDirection] = d.map { [$0] } ?? [.expense, .income]
        for dir in dirs {
            for c in CategoryRules.active(dir, state: state) where !out.contains(where: { $0.name == c.name }) { out.append(c) }
        }
        return out
    }

    /// Picked names still offered after 收支 changes.
    public static func keptNames(_ names: [String], direction: CategoryDirection?, state: FinanceState) -> [String] {
        let offered = Set(filterCategories(direction, state: state).map(\.name))
        return names.filter { offered.contains($0) }
    }

    // MARK: 账户详情

    /// 「本月收 S$0.00 · 支 S$50.00」 in the account's currency.
    public static func monthFlow(_ accountId: String, state: FinanceState, today: String) -> String {
        guard let a = state.account(accountId) else { return "" }
        let m = Periods.month(of: today)
        let mine = state.entries.filter { $0.accountId == accountId && m.contains($0.date) }
        let i = mine.filter { $0.direction == .income }.reduce(Decimal(0)) { $0 + $1.accountAmount }
        let o = mine.filter { $0.direction == .expense }.reduce(Decimal(0)) { $0 + $1.accountAmount }
        return "本月收 \(MoneyText.text(i, a.currency, state: state)) · 支 \(MoneyText.text(o, a.currency, state: state))"
    }

    public static func recent(scope: AccountScope, state: FinanceState, limit: Int) -> [Entry] {
        Array(sorted(state.entries.filter { Scope.contains($0, scope, state: state) }).prefix(limit))
    }
}

// MARK: - 首页两个 tab

public struct CategoryBudgetRow: Equatable, Sendable, Identifiable {
    public var id: String { categoryId }
    public var categoryId: String
    public var icon: String
    public var name: String
    public var spentText: String          // 「¥229 / ¥654」
    public var footText: String           // 「剩余 ¥425 · 本月自动 ¥2,803」
    public var level: BudgetLevel
    public var ratio: Double              // bar fill, at most 1
}

public enum HomeTabs {
    /// 分类预算 · 本周: each expense category with a budget, in category order.
    public static func categoryBudgets(state: FinanceState, today: String) -> [CategoryBudgetRow] {
        let d = state.settings.displayCurrency, week = Periods.week(of: today)
        return CategoryRules.active(.expense, state: state).compactMap { c in
            guard let b = Budgets.weekly(c.id, state: state) else { return nil }
            let spent = Budgets.spent(state: state, in: week, categoryId: c.id)
            let ratio = b > 0 ? min(1, Dec.double(spent / b)) : 0
            return CategoryBudgetRow(
                categoryId: c.id, icon: c.icon, name: c.name,
                spentText: "\(MoneyText.text(spent, d, state: state, decimals: 0)) / \(MoneyText.text(b, d, state: state, decimals: 0))",
                footText: Budgets.leftText(spent: spent, budget: b, currency: d, state: state)
                    + " · 本月自动 " + MoneyText.text(Budgets.monthly(weekly: b, month: today), d, state: state, decimals: 0),
                level: Budgets.level(spent: spent, budget: b), ratio: ratio)
        }
    }

    /// 最近账单: the 10 newest, grouped by day.
    public static func recent(state: FinanceState, today: String, limit: Int = 10) -> [BillDay] {
        Bills.days(Bills.recent(scope: .all, state: state, limit: limit), state: state, today: today)
    }
}
