import Foundation
import FinanceModel
import HealthDomain

// Spec 钱袋「统计」: 本月 / 上月 / 今年; 支出、收入、结余; 近 6 个月支出; 支出构成; 各账户分析; 分类排行.

public enum StatsPeriod: String, CaseIterable, Sendable {
    case month, lastMonth, year
    public var title: String { switch self { case .month: "本月"; case .lastMonth: "上月"; case .year: "今年" } }

    public func range(today: String) -> FinanceRange {
        switch self {
        case .month: return Periods.month(of: today)
        case .lastMonth: return Periods.month(of: HealthDate.adding(-1, to: Periods.month(of: today).from))
        case .year: return FinanceRange(from: String(today.prefix(4)) + "-01-01", to: String(today.prefix(4)) + "-12-31")
        }
    }
}

public struct StatsMonth: Equatable, Sendable {
    public var label: String              // 「11月」
    public var value: Decimal
    public var highlighted: Bool
}

public struct StatsSlice: Equatable, Sendable {
    public var name: String
    public var icon: String
    public var value: Decimal
    public var share: Double              // of all expense in the period
    public var bar: Double                // against the largest
}

public struct StatsAccount: Equatable, Sendable {
    public var accountId: String
    public var flag: String
    public var title: String              // 「星展银行 DBS · USD」
    public var subtitle: String           // 「收入 US$0.00 · 余额 US$141.00」
    public var amount: String             // expense in the account's currency
    public var side: String               // 「≈ ¥420.08」 or 「支出」
    public var bar: Double
}

public struct StatsView: Equatable, Sendable {
    public var currency: String
    public var expense: Decimal
    public var income: Decimal
    public var net: Decimal
    public var caption: String
    public var months: [StatsMonth]
    /// Every expense category, largest first.
    public var categories: [StatsSlice]
    /// 支出构成: the first 5, plus 「其余分类」 for the rest.
    public var donut: [StatsSlice]
    public var legend: [StatsSlice]
    public var ranking: [StatsSlice]
    /// 各账户分析 / 各币种账户分析 (nil when one account is picked or there is only one).
    public var accountsTitle: String?
    public var accounts: [StatsAccount]
}

public enum Stats {
    public static let top = 5

    /// The amount an entry moved, in `currency` (exact when it is the account's own currency).
    static func value(_ e: Entry, in currency: String, state: FinanceState) -> Decimal {
        guard let a = state.account(e.accountId) else { return Rates.convert(e.amount, from: e.currency, to: currency, state: state) }
        return Rates.convert(e.accountAmount, from: a.currency, to: currency, state: state)
    }

    public static func percent(_ share: Double) -> String { String(format: "%.1f%%", share * 100) }

    public static func view(scope: AccountScope, period: StatsPeriod, state: FinanceState, today: String) -> StatsView {
        let scope = Scope.valid(scope, state: state)
        let single = Scope.singleAccount(scope, state: state)
        // One account: its own currency (user, 2026-11-22); otherwise the display currency.
        let cur = single?.currency ?? state.settings.displayCurrency
        let inScope = state.entries.filter { Scope.contains($0, scope, state: state) }
        let r = period.range(today: today)
        let list = inScope.filter { r.contains($0.date) }
        func sum(_ l: [Entry], _ d: EntryDirection) -> Decimal { l.filter { $0.direction == d }.reduce(0) { $0 + value($1, in: cur, state: state) } }
        let out = sum(list, .expense), inc = sum(list, .income)

        // caption
        var caption = "\(Scope.label(scope, state: state)) · 以 \(CurrencyRules.flag(cur)) \(cur) 显示"
        if let a = single {
            caption += " · 当前余额 " + MoneyText.text(Balances.balance(a.id, state: state), a.currency, state: state)
        } else {
            let curs = Set(list.compactMap { state.account($0.accountId)?.currency ?? $0.currency })
            if curs.count > 1 || (curs.count == 1 && curs.first != cur) { caption += "，其他币种按汇率折算" }
        }

        // 近 6 个月 (the scope applies, the period does not)
        let first = Periods.month(of: today).from
        let hi = period == .lastMonth ? 4 : 5
        let months: [StatsMonth] = (0..<6).map { i in
            var m = first
            for _ in 0..<(5 - i) { m = Periods.month(of: HealthDate.adding(-1, to: m)).from }
            let mr = Periods.month(of: m)
            return StatsMonth(label: "\(Int(m.dropFirst(5).prefix(2)) ?? 0)月", value: sum(inScope.filter { mr.contains($0.date) }, .expense),
                              highlighted: i == hi)
        }

        // categories (by name; order of categories breaks ties)
        var by: [String: Decimal] = [:], icon: [String: String] = [:], order: [String: Int] = [:]
        for e in list where e.direction == .expense {
            let n = CategoryRules.name(e.categoryId, state: state)
            by[n, default: 0] += value(e, in: cur, state: state)
            icon[n] = icon[n] ?? CategoryRules.icon(e.categoryId, state: state)
            order[n] = order[n] ?? e.categoryId.flatMap { state.category($0)?.order } ?? 99
        }
        let total = by.values.reduce(0, +)
        let sortedNames = by.keys.sorted { a, b in
            if by[a]! != by[b]! { return by[a]! > by[b]! }
            return (order[a]!, a) < (order[b]!, b)
        }
        let maxV = sortedNames.first.map { by[$0]! } ?? 0
        let slices = sortedNames.map { n in
            StatsSlice(name: n, icon: icon[n]!, value: by[n]!, share: total > 0 ? Dec.double(by[n]! / total) : 0,
                       bar: maxV > 0 ? Dec.double(by[n]! / maxV) : 0)
        }
        var donut = Array(slices.prefix(top))
        if slices.count > top {
            let rest = slices.dropFirst(top).reduce(Decimal(0)) { $0 + $1.value }
            donut.append(StatsSlice(name: "其余分类", icon: "", value: rest, share: total > 0 ? Dec.double(rest / total) : 0, bar: 0))
        }

        // 各账户分析
        var title: String?
        var accounts: [StatsAccount] = []
        if single == nil {
            let ids = Scope.accountIds(scope, state: state)
            let accs = state.accounts.filter { $0.archived != true && (ids?.contains($0.id) ?? true) }
            if accs.count > 1 {
                title = scope == .all ? "各账户分析" : "各币种账户分析"
                let d = state.settings.displayCurrency
                var rows: [(StatsAccount, Decimal)] = accs.map { a in
                    let mine = list.filter { $0.accountId == a.id }
                    let o = mine.filter { $0.direction == .expense }.reduce(Decimal(0)) { $0 + $1.accountAmount }
                    let i = mine.filter { $0.direction == .income }.reduce(Decimal(0)) { $0 + $1.accountAmount }
                    let ob = Rates.convert(o, from: a.currency, to: d, state: state)
                    return (StatsAccount(accountId: a.id, flag: CurrencyRules.flag(a.currency), title: Bills.accountName(a.id, state: state),
                                         subtitle: "收入 \(MoneyText.text(i, a.currency, state: state)) · 余额 \(MoneyText.text(Balances.balance(a.id, state: state), a.currency, state: state))",
                                         amount: MoneyText.text(o, a.currency, state: state),
                                         side: a.currency != d ? "≈ " + MoneyText.text(ob, d, state: state) : "支出", bar: 0), ob)
                }
                rows.sort { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.title < $1.0.title }
                let mx = rows.first?.1 ?? 0
                accounts = rows.map { var a = $0.0; a.bar = mx > 0 ? Dec.double($0.1 / mx) : 0; return a }
            }
        }

        return StatsView(currency: cur, expense: out, income: inc, net: inc - out, caption: caption, months: months,
                         categories: slices, donut: donut, legend: Array(slices.prefix(top)), ranking: Array(slices.prefix(top)),
                         accountsTitle: title, accounts: accounts)
    }
}
