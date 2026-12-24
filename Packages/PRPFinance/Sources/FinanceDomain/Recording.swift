import Foundation
import FinanceModel
import HealthDomain

/// The moment of saving: local date, HH:mm and the ISO timestamp with offset.
public struct RecordClock: Equatable, Sendable {
    public var date: String
    public var time: String
    public var iso: String
    public init(date: String, time: String, iso: String) { self.date = date; self.time = time; self.iso = iso }
}

/// `title` set → a dialog (「还不能完成」); nil → a toast.
public struct RecordError: Error, Equatable, Sendable {
    public var title: String?
    public var message: String
    public init(title: String? = nil, message: String) { self.title = title; self.message = message }
}

/// The 记一笔 panel's state.
public struct EntryDraft: Equatable, Sendable {
    public var direction: CategoryDirection
    public var categoryId: String
    public var accountId: String
    public var currency: String
    public var amountText = "0"
    /// The unrounded amount after a currency switch (typing clears it).
    public var exact: Decimal?
    /// What the account was really charged, typed by the user when currencies differ (else the system rate).
    public var actualAccountAmount: Decimal?
    public var note = ""
    public var date: String
    public var lines: [EntryLine] = []

    public init(direction: CategoryDirection, categoryId: String, accountId: String, currency: String, date: String) {
        self.direction = direction; self.categoryId = categoryId; self.accountId = accountId; self.currency = currency; self.date = date
    }
}

public struct SaveResult: Equatable, Sendable {
    public var changes: FinanceChanges
    public var entry: Entry
    public var toast: String
}

public struct ItemsNote: Equatable, Sendable {
    public var text: String
    public var warn: Bool
    public init(text: String, warn: Bool) { self.text = text; self.warn = warn }
}

public struct OverBudget: Equatable, Sendable {
    public struct Row: Equatable, Sendable { public var label: String; public var detail: String }
    public var title = "超预算了"
    public var intro: String
    public var rows: [Row]
    public var note: String?
}

/// Spec「记一笔面板」: keypad, currencies, items, 完成 / 再记, the over-budget check.
public enum Recording {
    public static let keys = ["1", "2", "3", "⌫", "4", "5", "6", "C", "7", "8", "9", "取消", "再记", "0", ".", "完成"]

    public static func newDraft(state: FinanceState, today: String) -> EntryDraft? {
        guard let acc = AccountRules.cards(state: state).first?.accounts.first,
              let cat = CategoryRules.active(.expense, state: state).first else { return nil }
        return EntryDraft(direction: .expense, categoryId: cat.id, accountId: acc.id, currency: acc.currency, date: today)
    }

    public static func setDirection(_ d: CategoryDirection, _ x: EntryDraft, state: FinanceState) -> EntryDraft {
        var x = x; x.direction = d
        x.categoryId = CategoryRules.active(d, state: state).first?.id ?? x.categoryId
        return x
    }

    public static func setCategory(_ id: String, _ x: EntryDraft) -> EntryDraft { var x = x; x.categoryId = id; return x }
    public static func setNote(_ n: String, _ x: EntryDraft) -> EntryDraft { var x = x; x.note = n; return x }

    // MARK: keypad

    /// Digits, ⌫, C and . on a number text (at most 2 decimals, 9 characters).
    public static func pressText(_ k: String, _ t: String) -> String {
        switch k {
        case "⌫": return t.count > 1 ? String(t.dropLast()) : "0"
        case "C": return "0"
        case ".": return t.contains(".") ? t : t + "."
        default:
            guard k.count == 1, k.first!.isNumber else { return t }
            if let dot = t.firstIndex(of: "."), t[t.index(after: dot)...].count >= 2 { return t }
            if t == "0" { return k }
            return t.count < 9 ? t + k : t
        }
    }

    public static func press(_ k: String, _ x: EntryDraft) -> EntryDraft {
        var x = x
        let next = pressText(k, x.amountText)
        if next != x.amountText || k == "C" { x.exact = nil }
        x.amountText = next
        return x
    }

    public static func amount(_ x: EntryDraft) -> Decimal { x.exact ?? Decimal(string: x.amountText) ?? 0 }

    // MARK: currency / account

    /// Switching the currency converts what was typed (mock setEntryCur).
    public static func switchCurrency(_ code: String, _ x: EntryDraft, state: FinanceState) -> (draft: EntryDraft, toast: String?) {
        guard code != x.currency else { return (x, nil) }
        var x = x
        var toast: String?
        let v = amount(x)
        if v > 0 {
            let to = Rates.convert(v, from: x.currency, to: code, state: state)
            toast = "\(MoneyText.text(v, x.currency, state: state)) → \(MoneyText.text(to, code, state: state))"
            x.exact = to
            x.amountText = NumberText.plain(Dec.double(Dec.round(to)))
        }
        x.currency = code
        x.actualAccountAmount = nil
        return (x, toast)
    }

    /// Picking an account; with no amount yet the currency follows the account.
    public static func pickAccount(_ id: String, _ x: EntryDraft, state: FinanceState) -> EntryDraft {
        var x = x; x.accountId = id; x.actualAccountAmount = nil
        if amount(x) <= 0, let a = state.account(id) { x.currency = a.currency; x.exact = nil }
        return x
    }

    public static func conversionText(_ x: EntryDraft, state: FinanceState) -> String {
        guard let a = state.account(x.accountId) else { return "" }
        if x.currency == a.currency { return "\(CurrencyRules.flag(x.currency)) \(state.currency(x.currency)?.name ?? x.currency)" }
        if let real = x.actualAccountAmount {
            return "实际计入 \(MoneyText.text(real, a.currency, state: state)) \(a.currency) 账户（按账户实际扣款）"
        }
        let v = Rates.convert(amount(x), from: x.currency, to: a.currency, state: state)
        let rate = Rates.convert(1, from: x.currency, to: a.currency, state: state)
        return "≈ \(MoneyText.text(v, a.currency, state: state)) 计入 \(a.currency) 账户 · 1 \(x.currency) = \(String(format: "%.4f", Dec.double(rate))) \(a.currency)"
    }

    // MARK: items

    public static func itemsSum(_ lines: [EntryLine]) -> Decimal { Dec.round(lines.reduce(Decimal(0)) { $0 + ($1.amount ?? 0) }) }

    public static func areas(_ lines: [EntryLine], state: FinanceState) -> [AreaId] {
        var out: [AreaId] = []
        for l in lines { if let a = state.item(l.itemId)?.area, !out.contains(a) { out.append(a) } }
        return out
    }

    /// An entry's areas come only from its item lines (no items = no area).
    public static func areas(of e: Entry, state: FinanceState) -> [AreaId] { areas(e.lines ?? [], state: state) }

    public static func areasText(_ lines: [EntryLine], state: FinanceState) -> String {
        areas(lines, state: state).map { state.areaName($0) }.joined(separator: " + ")
    }

    /// Checks new item lines and adds them; the total grows to the items' sum when it was less.
    public static func addLines(_ new: [EntryLine], to x: EntryDraft, state: FinanceState) -> Result<EntryDraft, RecordError> {
        var all = x.lines
        for var l in new {
            guard let it = state.item(l.itemId) else { return .failure(RecordError(message: "找不到物品")) }
            if let a = l.amount, !(a >= 0 && a < 10_000_000) { return .failure(RecordError(message: "\(it.name)：金额无效")) }
            switch it.kind {
            case .qty:
                let q = l.qty ?? 0
                if !(q > 0) || (it.unit == .piece && q != q.rounded()) {
                    return .failure(RecordError(message: "\(it.name)：" + (it.unit == .piece ? "个数要是整数" : "请填写重量")))
                }
            case .product:
                let spec = (l.spec ?? "").trimmingCharacters(in: .whitespaces)
                guard !spec.isEmpty else { return .failure(RecordError(message: "\(it.name)：请填写规格名称")) }
                if let size = l.specInfo?.size, !(size > 0) { return .failure(RecordError(message: "\(it.name)：净含量无效")) }
                if all.contains(where: { $0.itemId == l.itemId && $0.spec == spec }) {
                    return .failure(RecordError(message: "\(it.name)：同一个规格填了两次"))
                }
                l.spec = spec
                l.status = l.status ?? .full
            }
            l.amount = l.amount.map { Dec.round($0) }
            all.append(l)
        }
        var y = x
        y.lines = all
        let sum = itemsSum(all)
        if sum > 0 && amount(y) < sum { y.amountText = NumberText.plain(Dec.double(sum)); y.exact = nil }
        return .success(y)
    }

    public static func removeLine(at i: Int, _ x: EntryDraft) -> EntryDraft {
        var x = x; if x.lines.indices.contains(i) { x.lines.remove(at: i) }; return x
    }

    /// 「物品合计 xx」, red with 「总金额不能少于它」, or 「其余 xx 不算物品」.
    public static func itemsNote(_ x: EntryDraft, state: FinanceState) -> ItemsNote? {
        guard x.lines.contains(where: { $0.amount != nil }) else { return nil }
        let s = itemsSum(x.lines), v = amount(x), m = { MoneyText.text($0, x.currency, state: state) }
        if v < s { return ItemsNote(text: "物品合计 \(m(s)) · 总金额不能少于它", warn: true) }
        if v > s { return ItemsNote(text: "物品合计 \(m(s)) · 其余 \(m(v - s)) 不算物品", warn: false) }
        return ItemsNote(text: "物品合计 \(m(s))", warn: false)
    }

    // MARK: save

    public static func save(_ x: EntryDraft, state: FinanceState, clock: RecordClock, id: String) -> Result<SaveResult, RecordError> {
        let v = amount(x)
        guard v > 0 else { return .failure(RecordError(message: "请输入金额")) }
        guard let acc = state.account(x.accountId) else { return .failure(RecordError(message: "请先选择账户")) }
        if areas(x.lines, state: state).count > 1 && x.lines.contains(where: { $0.amount == nil }) {
            return .failure(RecordError(message: "跨区域的账单，每一行物品都要填金额"))
        }
        let sum = itemsSum(x.lines)
        if sum > Dec.round(v) {
            let m = { MoneyText.text($0, x.currency, state: state) }
            return .failure(RecordError(title: "还不能完成",
                                        message: "总金额 \(m(Dec.round(v))) 少于物品金额合计 \(m(sum))。请把总金额改成至少 \(m(sum))，或者修改物品的金额。"))
        }
        let offset = clock.iso.count > 19 ? String(clock.iso.dropFirst(19)) : ""
        let occurred = x.date == clock.date ? clock.iso : "\(x.date)T12:00:00\(offset)"
        let note = x.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = Entry(id: id, direction: x.direction == .income ? .income : .expense, categoryId: x.categoryId, accountId: acc.id,
                      amount: Dec.round(v), currency: x.currency,
                      accountAmount: Rates.accountAmount(v, currency: x.currency, account: acc, state: state, actual: x.actualAccountAmount),
                      occurredAt: occurred, createdAt: clock.iso, updatedAt: clock.iso,
                      note: note.isEmpty ? nil : String(note.prefix(60)), lines: x.lines.isEmpty ? nil : x.lines)
        var c = FinanceChanges(); c.entries = [e]
        let card = "\(acc.institution) · \(acc.currency)"
        return .success(SaveResult(changes: c, entry: e,
                                   toast: "\(card) \(e.direction == .income ? "收入" : "支出") \(MoneyText.text(e.accountAmount, acc.currency, state: state))"))
    }

    /// After saving. 再记: keep direction, category, account, currency and date; clear amount, note and items.
    /// 完成: the same, and the date goes back to today (the panel closes).
    public static func next(after x: EntryDraft, again: Bool, today: String) -> EntryDraft {
        var y = EntryDraft(direction: x.direction, categoryId: x.categoryId, accountId: x.accountId, currency: x.currency,
                           date: again ? x.date : today)
        y.amountText = "0"
        return y
    }

    // MARK: 超预算了

    /// After an expense: this week's / month's total budget and this category's week / month. Income is not checked.
    public static func overBudget(_ e: Entry, state: FinanceState) -> OverBudget? {
        guard e.direction == .expense else { return nil }
        let d = state.settings.displayCurrency
        let money = { (v: Decimal) in MoneyText.text(v, d, state: state, decimals: 0) }
        let week = Periods.week(of: e.date), month = Periods.month(of: e.date)
        let m = Int(e.date.dropFirst(5).prefix(2)) ?? 0
        var rows: [OverBudget.Row] = []
        func check(_ label: String, _ spent: Decimal, _ budget: Decimal) {
            if spent > budget { rows.append(.init(label: label, detail: "\(money(spent)) / \(money(budget)) · 超 \(money(spent - budget))")) }
        }
        let total = Budgets.weeklyTotal(state: state)
        if total > 0 {
            check("本周总预算", Budgets.spent(state: state, in: week), total)
            check("\(m) 月总预算（自动）", Budgets.spent(state: state, in: month), Budgets.monthly(weekly: total, month: e.date))
        }
        let name = CategoryRules.name(e.categoryId, state: state)
        let catBudget = e.categoryId.flatMap { Budgets.weekly($0, state: state) }
        if let cb = catBudget {
            check("\(name) · 本周", Budgets.spent(state: state, in: week, categoryId: e.categoryId), cb)
            check("\(name) · \(m) 月（自动）", Budgets.spent(state: state, in: month, categoryId: e.categoryId), Budgets.monthly(weekly: cb, month: e.date))
        }
        guard !rows.isEmpty else { return nil }
        return OverBudget(intro: "这笔 \(MoneyText.text(Rates.displayValue(e, state: state), d, state: state)) 记好了，下面的预算已经超出：",
                          rows: rows, note: catBudget == nil ? "「\(name)」还没设预算，也算在总预算里。" : nil)
    }

    // MARK: dates

    /// 「今天 · 周六」「昨天 · 周五」「11月18日 · 周三」「2025年12月31日 · 周三」.
    public static func dateLabel(_ d: String, today: String) -> String {
        let w = " · " + FinanceDates.weekday(d)
        if d == today { return "今天" + w }
        if d == HealthDate.adding(-1, to: today) { return "昨天" + w }
        if d == HealthDate.adding(-2, to: today) { return "前天" + w }
        let p = d.split(separator: "-").compactMap { Int($0) }
        return (d.prefix(4) == today.prefix(4) ? "" : "\(p[0])年") + "\(p[1])月\(p[2])日" + w
    }
}
