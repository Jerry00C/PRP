import Foundation
import FinanceModel
import HealthDomain

public enum Dec {
    /// Two decimals, halves away from zero (like the mock's Math.round for positive amounts).
    public static func round(_ v: Decimal, _ scale: Int = 2) -> Decimal {
        if v < 0 { return -round(-v, scale) }
        var x = v, r = Decimal()
        NSDecimalRound(&r, &x, scale, .plain)
        return r
    }
    public static func double(_ v: Decimal) -> Double { NSDecimalNumber(decimal: v).doubleValue }
    public static func from(_ v: Double) -> Decimal { Decimal(string: String(v)) ?? Decimal(v) }
}

/// 「¥54.50」「-S$1,170.00」「S$100」.
public enum MoneyText {
    public static func number(_ v: Decimal, decimals: Int = 2) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US")
        f.minimumFractionDigits = decimals; f.maximumFractionDigits = decimals; f.roundingMode = .halfUp
        return f.string(from: NSDecimalNumber(decimal: abs(v))) ?? "\(v)"
    }

    public static func text(_ v: Decimal, _ code: String, state: FinanceState, decimals: Int = 2) -> String {
        let sym = state.currency(code)?.symbol ?? code + " "
        return (v < 0 ? "-" : "") + sym + number(v, decimals: decimals)
    }
}

/// Manual exchange rates: 1 unit = rateToBase CNY.
public enum Rates {
    public static func rate(_ code: String, state: FinanceState) -> Decimal { state.currency(code)?.rateToBase ?? 1 }

    /// Unrounded conversion at the current rates.
    public static func convert(_ amount: Decimal, from: String, to: String, state: FinanceState) -> Decimal {
        from == to ? amount : amount * rate(from, state: state) / rate(to, state: state)
    }

    /// What the account really moves: the amount the user entered when the bank charged a different figure
    /// (user, 2026-11-21), otherwise the system rate, rounded to two decimals. Stored on the entry; later rate
    /// changes never touch it.
    public static func accountAmount(_ amount: Decimal, currency: String, account: Account, state: FinanceState,
                                     actual: Decimal?) -> Decimal {
        if let actual { return Dec.round(actual) }
        return Dec.round(convert(amount, from: currency, to: account.currency, state: state))
    }

    /// An entry in the display currency: its account amount converted at the current rate (mock valIn).
    public static func displayValue(_ e: Entry, state: FinanceState) -> Decimal {
        if let a = state.account(e.accountId) {
            return convert(e.accountAmount, from: a.currency, to: state.settings.displayCurrency, state: state)
        }
        return convert(e.amount, from: e.currency, to: state.settings.displayCurrency, state: state)
    }
}

public enum Balances {
    /// openingBalance + entries on or after the opening date (income +, expense −), in the account's currency.
    public static func balance(_ accountId: String, state: FinanceState) -> Decimal {
        guard let a = state.account(accountId) else { return 0 }
        var b = a.openingBalance
        for e in state.entries where e.date >= a.openingDate {
            if e.accountId == accountId {
                switch e.direction {
                case .income: b += e.accountAmount
                case .expense, .transfer: b -= e.accountAmount
                }
            } else if e.direction == .transfer, e.toAccountId == accountId {
                b += e.toAmount ?? 0
            }
        }
        return b
    }
}

/// Inclusive date range of local dates.
public struct FinanceRange: Equatable, Sendable {
    public var from: String
    public var to: String
    public init(from: String, to: String) { self.from = from; self.to = to }
    public func contains(_ d: String) -> Bool { d >= from && d <= to }
}

public enum FinanceDates {
    static let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    public static func weekday(_ d: String) -> String { names[HealthDate.weekday(d) - 1] }
}

/// Weeks run Monday–Sunday (as in Health).
public enum Periods {
    public static func week(of d: String) -> FinanceRange {
        let m = HealthDate.monday(of: d)
        return FinanceRange(from: m, to: HealthDate.adding(6, to: m))
    }

    public static func daysInMonth(_ d: String) -> Int {
        let first = String(d.prefix(7)) + "-01"
        var n = 28
        while String(HealthDate.adding(n, to: first).prefix(7)) == d.prefix(7) { n += 1 }
        return n
    }

    public static func month(of d: String) -> FinanceRange {
        let first = String(d.prefix(7)) + "-01"
        return FinanceRange(from: first, to: HealthDate.adding(daysInMonth(d) - 1, to: first))
    }
}
