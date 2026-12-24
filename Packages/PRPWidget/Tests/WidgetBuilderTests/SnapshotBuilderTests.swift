import XCTest
import FinanceModel
import FinanceDomain
import WidgetModel
import WidgetBuilder

private let docs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs").appendingPathComponent("seed")
private let today = "2026-11-20"   // Friday

// The Health part of the widget comes from the backend (GET /v1/health/widget, tested in Python); only 钱袋 is built here.
private func entry(_ id: String, _ cat: String, _ acc: String, _ amount: String, _ cur: String, accountAmount: String? = nil,
                   on date: String = today, at time: String = "12:00", note: String? = nil, income: Bool = false) -> Entry {
    let iso = "\(date)T\(time):00+08:00"
    return Entry(id: id, direction: income ? .income : .expense, categoryId: cat, accountId: acc, amount: Decimal(string: amount)!,
                 currency: cur, accountAmount: Decimal(string: accountAmount ?? amount)!, occurredAt: iso, createdAt: iso, updatedAt: iso, note: note)
}

/// Display SGD; DBS SGD + USD; the six bills of the design plus older ones and an income.
private func finance() throws -> FinanceState {
    var s = FinanceState().applying(try FinanceSeed.changes(Data(contentsOf: docs.appendingPathComponent("PRP_finance_seed.json")),
                                                            today: "2026-11-01", now: "2026-11-01T10:00:00+08:00"))
    s.settings.displayCurrency = "SGD"
    s.accounts = [Account(id: "sgd", institution: "DBS", accountType: .bank, currency: "SGD", openingBalance: 0, openingDate: "2026-11-01"),
                  Account(id: "usd", institution: "DBS", accountType: .bank, currency: "USD", openingBalance: 0, openingDate: "2026-11-01")]
    s.entries = [
        entry("a", "cat_dining", "sgd", "6.50", "SGD", at: "12:30", note: "海南鸡饭"),
        entry("b", "cat_transport", "sgd", "1.80", "SGD", at: "08:55", note: "MRT 通勤"),
        entry("c", "cat_dining", "sgd", "2.20", "SGD", at: "08:40", note: "楼下 Kopi"),
        entry("d", "cat_shopping", "usd", "59", "USD", on: "2026-11-19", at: "20:12", note: "Amazon 耳机"),
        entry("e", "cat_fun", "sgd", "27", "SGD", on: "2026-11-19", at: "15:20", note: "电影票"),
        entry("f", "cat_transport", "sgd", "4.81", "SGD", on: "2026-11-18", note: "巴士"),
        entry("g", "cat_daily", "sgd", "24.63", "SGD", on: "2026-11-17"),                       // 7th: not listed
        entry("h", "cat_transport", "sgd", "10.28", "SGD", on: "2026-11-15"),                    // last week
        entry("i", "cat_salary", "sgd", "5000", "SGD", at: "09:00", income: true),             // income: never listed
    ]
    return s
}

final class SnapshotBuilderTests: XCTestCase {
    // 今天 / 本周（周一起）花费，按显示币种；最近 6 笔支出
    func testFinance() throws {
        let f = SnapshotBuilder.finance(try finance(), today: today)
        XCTAssertEqual(f.currency, "SGD")
        XCTAssertEqual(f.today, 10.5)
        XCTAssertEqual(f.week, 10.5 + 27 + 59 * 7.12 / 5.45 + 4.81 + 24.63, accuracy: 0.005)     // the USD bill at today's rate
        XCTAssertEqual(f.recent.map(\.name), ["海南鸡饭", "MRT 通勤", "楼下 Kopi", "Amazon 耳机", "电影票", "巴士"])
        XCTAssertEqual(f.recent.map(\.tag), ["餐", "交", "餐", "购", "娱", "交"])
        XCTAssertEqual(f.recent.map(\.amount), [-6.5, -1.8, -2.2, -59, -27, -4.81])
        XCTAssertEqual(f.recent.map(\.currency), ["SGD", "SGD", "SGD", "USD", "SGD", "SGD"])
        XCTAssertEqual(f.symbols?["USD"], "US$")
        // no note → the category name
        var s = try finance(); s.entries = [entry("z", "cat_daily", "sgd", "3", "SGD")]
        XCTAssertEqual(SnapshotBuilder.finance(s, today: today).recent.first?.name, "日用")
        XCTAssertEqual(SnapshotBuilder.finance(s, today: today).recent.first?.tag, "日")
    }
}
