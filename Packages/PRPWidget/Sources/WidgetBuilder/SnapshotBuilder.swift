import Foundation
import FinanceModel
import FinanceDomain
import WidgetModel

/// The 钱袋 part of the widget JSON. The Health part comes from the backend (`GET /v1/health/widget`); the App puts the two
/// together with the mood and writes the App Group file.
public enum SnapshotBuilder {
    // MARK: Finance

    /// 今天 / 本周 (Monday on) spending in 钱袋's display currency; the six latest expenses in their own currency.
    public static func finance(_ f: FinanceState, today: String) -> WidgetSnapshot.Finance {
        // Via the decimal text, so 4.81 stays 4.81 in the JSON (not 4.8100000000000005).
        func d(_ v: Decimal) -> Double { Double("\(Dec.round(v))") ?? Dec.double(v) }
        let recent = Bills.sorted(f.entries.filter { $0.direction == .expense }).prefix(6).map { e -> WidgetSnapshot.Recent in
            let cat = CategoryRules.name(e.categoryId, state: f)
            let note = (e.note ?? "").trimmingCharacters(in: .whitespaces)
            return .init(tag: String(cat.prefix(1)), name: note.isEmpty ? cat : note, amount: -d(e.amount), currency: e.currency)
        }
        return .init(currency: f.settings.displayCurrency,
                     today: d(Budgets.spent(state: f, in: FinanceRange(from: today, to: today))),
                     week: d(Budgets.spent(state: f, in: Periods.week(of: today))),
                     recent: Array(recent),
                     symbols: Dictionary(uniqueKeysWithValues: f.currencies.map { ($0.code, $0.symbol) }))
    }
}
