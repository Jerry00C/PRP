import Foundation
import FinanceModel
import HealthDomain

public struct FinanceError: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

extension Result where Failure == FinanceError {
    public var failureText: String? { if case .failure(let e) = self { e.message } else { nil } }
}

/// Deletes that may need a second tap.
public enum DeleteResult: Equatable, Sendable {
    case done(FinanceChanges)
    case confirm(String)       // the button's new text; tap again to delete
    case refused(String)
}

// MARK: - 币种与汇率

public enum CurrencyRules {
    /// Flag emoji from the first two letters of the code (SGD → 🇸🇬).
    public static func flag(_ code: String) -> String {
        String(code.uppercased().prefix(2).unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(Character.init))
    }

    /// Currencies that can be chosen (all have a rate): CNY, then the seed's, then the ones added.
    public static func choices(state: FinanceState) -> [Currency] {
        let order = ["CNY"] + state.builtInCurrencies.filter { $0 != "CNY" }
        let first = order.compactMap { state.currency($0) }
        return first + state.currencies.filter { !order.contains($0.code) }.sorted { $0.code < $1.code }
    }

    static func validRate(_ r: Decimal?) -> Bool { r.map { $0 > 0 && $0 < 10000 } ?? false }

    public static func add(code raw: String, name: String, symbol: String, rate: Decimal?, state: FinanceState,
                           now: String) -> Result<FinanceChanges, FinanceError> {
        let code = raw.trimmingCharacters(in: .whitespaces).uppercased()
        guard code.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil else { return .failure(FinanceError("币种代码是 3 个英文字母")) }
        if state.currency(code) != nil { return .failure(FinanceError("已有 \(code)")) }
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return .failure(FinanceError("请填写名称")) }
        guard validRate(rate), let rate else { return .failure(FinanceError("请先填写有效汇率")) }
        let sym = symbol.trimmingCharacters(in: .whitespaces)
        var c = FinanceChanges()
        c.currencies = [Currency(code: code, name: String(n.prefix(6)), symbol: sym.isEmpty ? code + " " : String(sym.prefix(4)),
                                 rateToBase: rate, updatedAt: now)]
        return .success(c)
    }

    /// 保存汇率: every listed rate must be valid.
    public static func setRates(_ rates: [String: Decimal?], state: FinanceState, now: String) -> Result<FinanceChanges, FinanceError> {
        var c = FinanceChanges()
        for (code, r) in rates.sorted(by: { $0.key < $1.key }) where code != "CNY" {
            guard validRate(r), let r, var cur = state.currency(code) else { return .failure(FinanceError("请输入有效汇率")) }
            if cur.rateToBase != r { cur.rateToBase = r; cur.updatedAt = now; c.currencies.append(cur) }
        }
        return .success(c)
    }

    public static func inUse(_ code: String, state: FinanceState) -> Bool {
        state.accounts.contains { $0.currency == code } || state.entries.contains { $0.currency == code }
            || state.budget.weeklyByCategory.values.contains { $0.currency == code }
    }

    /// Only currencies added later, not used, and not the display currency.
    public static func canDelete(_ code: String, state: FinanceState) -> Bool {
        code != "CNY" && !state.builtInCurrencies.contains(code) && code != state.settings.displayCurrency && !inUse(code, state: state)
    }

    public static func delete(_ code: String, state: FinanceState) -> Result<FinanceChanges, FinanceError> {
        guard canDelete(code, state: state) else { return .failure(FinanceError("\(code) 已被账户或账单使用，不能删除")) }
        var c = FinanceChanges(); c.deleteCurrencyCodes = [code]
        return .success(c)
    }

    public static func setDisplay(_ code: String) -> FinanceChanges {
        var c = FinanceChanges(); c.settings = FinanceSettings(displayCurrency: code); return c
    }

    /// 「4 个币种 · 1 SGD = 5.45 CNY」
    public static func summary(state: FinanceState) -> String {
        let n = "\(state.currencies.count) 个币种"
        guard let other = choices(state: state).first(where: { $0.code != "CNY" }) else { return n }
        return n + " · 1 \(other.code) = \(other.rateToBase) CNY"
    }
}

// MARK: - 分类

public enum CategoryRules {
    public static func active(_ dir: CategoryDirection, state: FinanceState) -> [FinanceCategory] {
        state.categories.filter { $0.direction == dir && $0.archived != true }.sorted { ($0.order, $0.id) < ($1.order, $1.id) }
    }

    public static func usage(_ id: String, state: FinanceState) -> Int { state.entries.filter { $0.categoryId == id }.count }

    /// Archived categories keep their name on old entries.
    public static func name(_ id: String?, state: FinanceState) -> String { id.flatMap { state.category($0)?.name } ?? "其他" }

    public static func icon(_ id: String?, state: FinanceState) -> String { id.flatMap { state.category($0)?.icon } ?? "🏷️" }

    public static func add(name raw: String, icon: String, direction: CategoryDirection, state: FinanceState,
                           newId: String) -> Result<FinanceChanges, FinanceError> {
        let n = raw.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return .failure(FinanceError("请填写分类名")) }
        if active(direction, state: state).contains(where: { $0.name == n }) { return .failure(FinanceError("已有这个分类")) }
        let order = (state.categories.filter { $0.direction == direction }.map(\.order).max() ?? -1) + 1
        let ic = icon.trimmingCharacters(in: .whitespaces)
        var c = FinanceChanges()
        c.categories = [FinanceCategory(id: newId, name: String(n.prefix(8)), icon: ic.isEmpty ? "🏷️" : String(ic.prefix(2)),
                                 direction: direction, order: order)]
        return .success(c)
    }

    /// 删除 = 归档 (old entries keep it); used ones need a second tap; at least one stays.
    public static func delete(_ id: String, confirmed: Bool, state: FinanceState) -> DeleteResult {
        guard var cat = state.category(id) else { return .refused("找不到分类") }
        if active(cat.direction, state: state).count <= 1 { return .refused("至少保留一个分类") }
        let n = usage(id, state: state)
        if n > 0 && !confirmed { return .confirm("有 \(n) 笔，再点删除") }
        cat.archived = true
        var c = FinanceChanges()
        c.categories = [cat]
        if state.budget.weeklyByCategory[id] != nil {
            var b = state.budget; b.weeklyByCategory.removeValue(forKey: id); c.budget = b
        }
        return .done(c)
    }

    /// 「支出 12 · 收入 5」
    public static func summary(state: FinanceState) -> String {
        "支出 \(active(.expense, state: state).count) · 收入 \(active(.income, state: state).count)"
    }
}

// MARK: - 账户

/// A card = the accounts that share institution + name (one per currency).
public struct AccountCard: Equatable, Sendable, Identifiable {
    public var id: String
    public var type: AccountType
    public var institution: String
    public var name: String?
    public var accounts: [Account]
    public var balances: [String: Decimal]       // account id → balance in its currency
    public var total: Decimal                    // display currency
    /// One account in the display currency: show 「余额」 instead of 「合计折合」.
    public var single: Bool
}

public struct AccountGroup: Equatable, Sendable {
    public var type: AccountType
    public var title: String                     // 「银行卡 · 2」
    public var total: Decimal
    public var cards: [AccountCard]
}

public struct NetWorth: Equatable, Sendable {
    public struct Part: Equatable, Sendable { public var title: String; public var total: Decimal; public var share: Double }
    public var total: Decimal
    public var assets: Decimal
    public var overdraft: Decimal?               // only when some balance is negative
    public var distribution: [Part]              // cards with a positive total, largest first
    public var perCard: [Part]
}

public struct AccountDraft: Equatable, Sendable {
    public var existingIds: [String] = []
    public var type: AccountType
    public var institution: String
    public var name: String
    public var openingDate: String
    /// Selected currencies → opening balance (nil = 0).
    public var balances: [String: Decimal?] = [:]

    public init(type: AccountType, institution: String, name: String = "", openingDate: String) {
        self.type = type; self.institution = institution; self.name = name; self.openingDate = openingDate
    }

    public init(card: AccountCard, state: FinanceState) {
        self.init(type: card.type, institution: card.institution, name: card.name ?? "",
                  openingDate: card.accounts.map(\.openingDate).min() ?? "")
        existingIds = card.accounts.map(\.id)
        for a in card.accounts { balances[a.currency] = a.openingBalance }
    }
}

public enum AccountRules {
    /// The add-account form only offers bank and cash (Spec).
    public static let typeChoices: [AccountType] = [.bank, .cash]

    public static func typeName(_ t: AccountType) -> String {
        switch t { case .bank: "银行卡"; case .cash: "现金"; case .wallet: "电子钱包"; case .credit: "信用卡"; case .investment: "投资" }
    }

    public static func typeIcon(_ t: AccountType) -> String {
        switch t { case .bank: "🏦"; case .cash: "💵"; case .wallet: "📱"; case .credit: "💳"; case .investment: "📈" }
    }

    static let typeOrder: [AccountType] = [.bank, .cash, .wallet, .credit, .investment]

    public static func cards(state: FinanceState) -> [AccountCard] {
        let live = state.accounts.filter { $0.archived != true }
        var keys: [String] = []
        var byKey: [String: [Account]] = [:]
        for a in live.sorted(by: { ($0.institution, $0.name ?? "", $0.id) < ($1.institution, $1.name ?? "", $1.id) }) {
            let k = "\(a.accountType.rawValue)|\(a.institution)|\(a.name ?? "")"
            if byKey[k] == nil { keys.append(k) }
            byKey[k, default: []].append(a)
        }
        let order = { (c: AccountCard) in typeOrder.firstIndex(of: c.type) ?? 9 }
        let cur = choices(state)
        return keys.map { k in
            let accs = byKey[k]!.sorted { (cur.firstIndex(of: $0.currency) ?? 99, $0.id) < (cur.firstIndex(of: $1.currency) ?? 99, $1.id) }
            var bal: [String: Decimal] = [:]
            for a in accs { bal[a.id] = Balances.balance(a.id, state: state) }
            let total = accs.reduce(Decimal(0)) { $0 + Rates.convert(bal[$1.id]!, from: $1.currency, to: state.settings.displayCurrency, state: state) }
            return AccountCard(id: k, type: accs[0].accountType, institution: accs[0].institution, name: accs[0].name, accounts: accs,
                               balances: bal, total: total, single: accs.count == 1 && accs[0].currency == state.settings.displayCurrency)
        }.enumerated().sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }.map(\.element)
    }

    static func choices(_ state: FinanceState) -> [String] { CurrencyRules.choices(state: state).map(\.code) }

    public static func groups(state: FinanceState) -> [AccountGroup] {
        let cs = cards(state: state)
        return typeOrder.compactMap { t in
            let list = cs.filter { $0.type == t }
            guard !list.isEmpty else { return nil }
            return AccountGroup(type: t, title: "\(typeName(t)) · \(list.count)", total: list.reduce(0) { $0 + $1.total }, cards: list)
        }
    }

    public static func netWorth(state: FinanceState) -> NetWorth {
        var assets: Decimal = 0, debt: Decimal = 0
        let d = state.settings.displayCurrency
        for a in state.accounts where a.archived != true {
            let b = Rates.convert(Balances.balance(a.id, state: state), from: a.currency, to: d, state: state)
            if b >= 0 { assets += b } else { debt -= b }
        }
        let cs = cards(state: state)
        let pos = cs.filter { $0.total > 0 }.sorted { $0.total > $1.total }
        let share = { (v: Decimal) in assets > 0 ? Dec.double(v / assets) : 0 }
        return NetWorth(total: assets - debt, assets: assets, overdraft: debt > 0 ? debt : nil,
                        distribution: pos.map { .init(title: $0.institution, total: $0.total, share: share($0.total)) },
                        perCard: cs.map { .init(title: $0.institution, total: $0.total, share: share($0.total)) })
    }

    public static func save(_ d: AccountDraft, state: FinanceState, newId: (String) -> String) -> Result<FinanceChanges, FinanceError> {
        let inst = d.institution.trimmingCharacters(in: .whitespaces)
        guard !inst.isEmpty else { return .failure(FinanceError("请填写名称")) }
        guard !d.balances.isEmpty else { return .failure(FinanceError("至少选择一个币种")) }
        guard HealthDate.isValid(d.openingDate) else { return .failure(FinanceError("请选择开始日期")) }
        for (_, v) in d.balances { if let v, abs(v) > 1_000_000_000 { return .failure(FinanceError("请输入有效金额")) } }
        let old = d.existingIds.compactMap { state.account($0) }
        let removed = old.filter { d.balances[$0.currency] == nil }
        if let used = removed.first(where: { a in state.entries.contains { $0.accountId == a.id } }) {
            return .failure(FinanceError("\(used.currency) 账户还有账单，不能移除"))
        }
        let name = d.name.trimmingCharacters(in: .whitespaces)
        var c = FinanceChanges()
        c.deleteAccountIds = Set(removed.map(\.id))
        for code in choices(state) where d.balances.keys.contains(code) {
            let ex = old.first { $0.currency == code }
            c.accounts.append(Account(id: ex?.id ?? newId(code), institution: String(inst.prefix(30)), name: name.isEmpty ? nil : String(name.prefix(40)),
                                      accountType: d.type, currency: code, openingBalance: Dec.round((d.balances[code] ?? nil) ?? 0),
                                      openingDate: d.openingDate, archived: ex?.archived))
        }
        return .success(c)
    }

    /// 删除账户: not while it has entries; at least one card stays; second tap confirms.
    public static func delete(_ ids: [String], confirmed: Bool, state: FinanceState) -> DeleteResult {
        let n = state.entries.filter { ids.contains($0.accountId) }.count
        if n > 0 { return .refused("该账户有 \(n) 笔账单，暂不能删除") }
        if cards(state: state).count <= 1 { return .refused("至少保留一个账户") }
        if !confirmed { return .confirm("再点一次确认删除") }
        var c = FinanceChanges(); c.deleteAccountIds = Set(ids)
        return .done(c)
    }
}

// MARK: - 预算设置

public struct BudgetPreview: Equatable, Sendable {
    public var weekly: String
    public var monthly: String
    public init(weekly: String, monthly: String) { self.weekly = weekly; self.monthly = monthly }
}

public enum BudgetRules {
    /// Weekly amounts typed in the display currency; empty or 0 = no budget for that category.
    public static func save(_ values: [String: Decimal?], state: FinanceState) -> Result<FinanceChanges, FinanceError> {
        var b = Budget()
        for (cat, v) in values {
            guard let v else { continue }
            guard v >= 0, v < 1_000_000_000 else { return .failure(FinanceError("请输入有效金额")) }
            if v > 0 { b.weeklyByCategory[cat] = Money(amount: Dec.round(v), currency: state.settings.displayCurrency) }
        }
        var c = FinanceChanges(); c.budget = b
        return .success(c)
    }

    /// Live total under the inputs: 「每周总预算」 and 「本月（自动）」.
    public static func preview(_ values: [String: Decimal?], state: FinanceState, today: String? = nil) -> BudgetPreview {
        let t = values.values.reduce(Decimal(0)) { $0 + max(0, ($1 ?? 0)) }
        let d = state.settings.displayCurrency
        return BudgetPreview(weekly: MoneyText.text(t, d, state: state),
                             monthly: MoneyText.text(Budgets.monthly(weekly: t, month: today ?? state.startedOn ?? "2026-11-01"), d, state: state, decimals: 0))
    }

    /// 「每周 S$650 · 6 个分类」 / 「未设置」
    public static func summary(state: FinanceState) -> String {
        let t = Budgets.weeklyTotal(state: state)
        guard t > 0 else { return "未设置" }
        return "每周 \(MoneyText.text(t, state.settings.displayCurrency, state: state, decimals: 0)) · \(state.budget.weeklyByCategory.count) 个分类"
    }
}
