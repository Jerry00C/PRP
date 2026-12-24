import Foundation
import FinanceModel

public enum BudgetLevel: Equatable, Sendable {
    case normal
    case warning     // spent ≥ 80 % (yellow)
    case over        // spent > 100 % (orange, 「超支」)
}

/// Weekly budgets per category in the display currency at current rates.
public enum Budgets {
    public static func weekly(_ categoryId: String, state: FinanceState) -> Decimal? {
        state.budget.weeklyByCategory[categoryId].map {
            Rates.convert($0.amount, from: $0.currency, to: state.settings.displayCurrency, state: state)
        }
    }

    /// 每周总预算 = Σ categories (not stored).
    public static func weeklyTotal(state: FinanceState) -> Decimal {
        state.budget.weeklyByCategory.keys.reduce(0) { $0 + (weekly($1, state: state) ?? 0) }
    }

    /// 月预算（自动）= weekly ÷ 7 × days in that month.
    public static func monthly(weekly: Decimal, month: String) -> Decimal {
        Dec.round(weekly / 7 * Decimal(Periods.daysInMonth(month)))
    }

    /// 已花: every expense in the range (with or without a budget), in the display currency.
    public static func spent(state: FinanceState, in r: FinanceRange, categoryId: String? = nil) -> Decimal {
        state.entries.filter { $0.direction == .expense && r.contains($0.date) && (categoryId == nil || $0.categoryId == categoryId) }
            .reduce(0) { $0 + Rates.displayValue($1, state: state) }
    }

    /// Expense in categories that have no budget.
    public static func unbudgetedSpent(state: FinanceState, in r: FinanceRange) -> Decimal {
        state.entries.filter { e in
            e.direction == .expense && r.contains(e.date) && e.categoryId.map { state.budget.weeklyByCategory[$0] == nil } ?? true
        }.reduce(0) { $0 + Rates.displayValue($1, state: state) }
    }

    /// 「本周有 ¥xx 花在没设预算的分类 · 去设置 ›」 — only when some budget exists and the amount is noticeable.
    public static func unbudgetedNote(state: FinanceState, today: String) -> String? {
        guard weeklyTotal(state: state) > 0 else { return nil }
        let v = unbudgetedSpent(state: state, in: Periods.week(of: today))
        guard v > Decimal(string: "0.5")! else { return nil }
        return "本周有 \(MoneyText.text(v, state.settings.displayCurrency, state: state, decimals: 0)) 花在没设预算的分类 · 去设置 ›"
    }

    public static func level(spent: Decimal, budget: Decimal) -> BudgetLevel {
        guard budget > 0 else { return .normal }
        if spent > budget { return .over }
        return spent / budget >= Decimal(string: "0.8")! ? .warning : .normal
    }

    /// 「剩余 S$20」/「超支 S$5」.
    public static func leftText(spent: Decimal, budget: Decimal, currency: String, state: FinanceState) -> String {
        let left = budget - spent
        return (left >= 0 ? "剩余 " : "超支 ") + MoneyText.text(abs(left), currency, state: state, decimals: 0)
    }
}
