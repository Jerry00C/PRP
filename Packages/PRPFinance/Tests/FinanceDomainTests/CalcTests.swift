import XCTest
import FinanceModel
import FinanceDomain
import HealthModel

let docs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs").appendingPathComponent("seed")

/// State after the first launch on Saturday 11/21: only PRP_finance_seed.json.
func seeded() throws -> FinanceState {
    FinanceState().applying(try FinanceSeed.changes(Data(contentsOf: docs.appendingPathComponent("PRP_finance_seed.json")),
                                                    today: "2026-11-21", now: "2026-11-21T10:00:00+08:00"))
}

func d(_ s: String) -> Decimal { Decimal(string: s)! }

/// Adds an account (the user sets accounts up; the seed has none).
func withAccount(_ s: inout FinanceState, id: String, currency: String, opening: String = "0", date: String = "2026-11-01") {
    s.accounts.append(Account(id: id, institution: "Bank", accountType: .bank, currency: currency,
                              openingBalance: d(opening), openingDate: date))
}

func entry(_ id: String, _ dir: EntryDirection, _ cat: String, account: String, _ amount: String, _ cur: String,
           accountAmount: String? = nil, on date: String = "2026-11-20", lines: [EntryLine]? = nil) -> Entry {
    Entry(id: id, direction: dir, categoryId: cat, accountId: account, amount: d(amount), currency: cur,
          accountAmount: d(accountAmount ?? amount), occurredAt: "\(date)T12:00:00+08:00",
          createdAt: "\(date)T12:00:00+08:00", updatedAt: "\(date)T12:00:00+08:00", lines: lines)
}

/// Guide「规则清单与测试用例 → 计算」. Rates as seeded: SGD 5.45, USD 7.12, CAD 5.08 (per 1 unit, in CNY).
final class CalcTests: XCTestCase {
    // 跨币种计入：用 CNY 账户记 59 USD → accountAmount 420.08 CNY，之后改 USD 汇率不变
    func testAccountAmountAcrossCurrencies() throws {
        var s = try seeded()
        withAccount(&s, id: "cmb", currency: "CNY")
        XCTAssertEqual(Rates.accountAmount(d("59"), currency: "USD", account: s.account("cmb")!, state: s, actual: nil), d("420.08"))
        // the amount the bank really took wins when it is entered (user, 2026-11-21)
        XCTAssertEqual(Rates.accountAmount(d("59"), currency: "USD", account: s.account("cmb")!, state: s, actual: d("418.6")), d("418.6"))
        s.entries = [entry("e1", .expense, "cat_shopping", account: "cmb", "59", "USD", accountAmount: "420.08")]
        s.currencies[s.currencies.firstIndex { $0.code == "USD" }!].rateToBase = d("7.30")
        XCTAssertEqual(Balances.balance("cmb", state: s), d("-420.08"))       // stored amount, not re-converted
        XCTAssertEqual(Rates.displayValue(s.entries[0], state: s), d("420.08")) // display CNY from the account amount
    }

    // 显示换算：10 SGD，显示币种 CNY → 54.50；改 SGD 汇率后统计跟着变
    func testDisplayConversion() throws {
        var s = try seeded()
        withAccount(&s, id: "dbs", currency: "SGD")
        s.entries = [entry("e1", .expense, "cat_dining", account: "dbs", "10", "SGD")]
        XCTAssertEqual(Rates.displayValue(s.entries[0], state: s), d("54.5"))
        XCTAssertEqual(MoneyText.text(Rates.displayValue(s.entries[0], state: s), "CNY", state: s), "¥54.50")
        s.currencies[s.currencies.firstIndex { $0.code == "SGD" }!].rateToBase = d("5.5")
        XCTAssertEqual(Rates.displayValue(s.entries[0], state: s), d("55"))
        s.settings.displayCurrency = "SGD"
        XCTAssertEqual(Rates.displayValue(s.entries[0], state: s), d("10"))
        XCTAssertEqual(Rates.convert(d("10"), from: "SGD", to: "USD", state: s), d("55") / d("7.12"))
    }

    // 账户余额：期初 1000 SGD，支出 30、收入 200 → 1170 SGD（开始日期以前的流水不算）
    func testBalance() throws {
        var s = try seeded()
        withAccount(&s, id: "dbs", currency: "SGD", opening: "1000", date: "2026-11-10")
        s.entries = [entry("e1", .expense, "cat_dining", account: "dbs", "30", "SGD", on: "2026-11-12"),
                     entry("e2", .income, "cat_salary", account: "dbs", "200", "SGD", on: "2026-11-15"),
                     entry("e0", .expense, "cat_dining", account: "dbs", "99", "SGD", on: "2026-11-09")]
        XCTAssertEqual(Balances.balance("dbs", state: s), d("1170"))
        XCTAssertEqual(MoneyText.text(Balances.balance("dbs", state: s), "SGD", state: s), "S$1,170.00")
        XCTAssertEqual(MoneyText.text(d("-12.5"), "CNY", state: s), "-¥12.50")
    }

    // 周范围：今天 2026-11-21（周六）→ 本周 11/16–11/22
    func testPeriods() {
        XCTAssertEqual(Periods.week(of: "2026-11-21"), FinanceRange(from: "2026-11-16", to: "2026-11-22"))
        XCTAssertEqual(Periods.month(of: "2026-11-21"), FinanceRange(from: "2026-11-01", to: "2026-11-30"))
        XCTAssertEqual(Periods.daysInMonth("2026-11-21"), 30)
        XCTAssertEqual(Periods.daysInMonth("2028-02-03"), 29)
        XCTAssertEqual(FinanceDates.weekday("2026-11-21"), "周六")
    }

    /// 买菜 120 + 餐饮 220 + 交通 60 + 购物 150 + 日用 40 + 娱乐 60 (SGD / week), display SGD.
    func budgeted() throws -> FinanceState {
        var s = try seeded()
        s.settings.displayCurrency = "SGD"
        for (c, v) in [("cat_grocery", "120"), ("cat_dining", "220"), ("cat_transport", "60"), ("cat_shopping", "150"),
                       ("cat_daily", "40"), ("cat_fun", "60")] {
            s.budget.weeklyByCategory[c] = Money(amount: d(v), currency: "SGD")
        }
        withAccount(&s, id: "dbs", currency: "SGD")
        return s
    }

    // 总预算 = 各分类之和；月预算 = 每周 ÷ 7 × 当月天数
    func testBudgetTotals() throws {
        let s = try budgeted()
        XCTAssertEqual(Budgets.weeklyTotal(state: s), d("650"))
        XCTAssertEqual(Budgets.monthly(weekly: Budgets.weeklyTotal(state: s), month: "2026-11-21"), d("2785.71"))
        var cny = s; cny.settings.displayCurrency = "CNY"
        XCTAssertEqual(Budgets.weeklyTotal(state: cny), d("3542.5"))              // 650 × 5.45 at the current rate
        XCTAssertEqual(Budgets.weekly("cat_home", state: s), nil)
    }

    // 已花：本周居家（没设预算）花 100 → 算进总预算已花；首页提示「本周有 100 花在没设预算的分类」
    func testSpentIncludesUnbudgeted() throws {
        var s = try budgeted()
        s.entries = [entry("e1", .expense, "cat_home", account: "dbs", "100", "SGD", on: "2026-11-18"),
                     entry("e2", .expense, "cat_grocery", account: "dbs", "30", "SGD", on: "2026-11-19"),
                     entry("e3", .income, "cat_salary", account: "dbs", "500", "SGD", on: "2026-11-19"),
                     entry("e4", .expense, "cat_grocery", account: "dbs", "45", "SGD", on: "2026-11-10")]   // last week
        let week = Periods.week(of: "2026-11-21")
        XCTAssertEqual(Budgets.spent(state: s, in: week), d("130"))
        XCTAssertEqual(Budgets.spent(state: s, in: week, categoryId: "cat_grocery"), d("30"))
        XCTAssertEqual(Budgets.unbudgetedSpent(state: s, in: week), d("100"))
        XCTAssertEqual(Budgets.unbudgetedNote(state: s, today: "2026-11-21"), "本周有 S$100 花在没设预算的分类 · 去设置 ›")
        XCTAssertEqual(Budgets.spent(state: s, in: Periods.month(of: "2026-11-21")), d("175"))
        s.budget = Budget()
        XCTAssertNil(Budgets.unbudgetedNote(state: s, today: "2026-11-21"))        // no budget at all → 「＋ 按分类设置每周预算」
    }

    // 进度颜色：已花 / 预算 = 0.8 → 黄色；1.05 → 橙色 +「超支」
    func testProgressLevel() {
        XCTAssertEqual(Budgets.level(spent: d("80"), budget: d("100")), .warning)
        XCTAssertEqual(Budgets.level(spent: d("105"), budget: d("100")), .over)
        XCTAssertEqual(Budgets.level(spent: d("79.99"), budget: d("100")), .normal)
        XCTAssertEqual(Budgets.level(spent: d("100"), budget: d("100")), .warning)
        XCTAssertEqual(Budgets.leftText(spent: d("105"), budget: d("100"), currency: "SGD", state: FinanceState.withCurrencies), "超支 S$5")
        XCTAssertEqual(Budgets.leftText(spent: d("80"), budget: d("100"), currency: "SGD", state: FinanceState.withCurrencies), "剩余 S$20")
    }

    // 单价（按用量）：鸡蛋 10 个 4.20 → 0.42 / 个；燕麦 1000 g 5.60 → 2.80 / 斤
    func testUnitPriceByQuantity() throws {
        let s = try seeded()
        XCTAssertEqual(UnitPrice.perUnit(amount: d("4.20"), qty: 10, unit: .piece), d("0.42"))
        XCTAssertEqual(UnitPrice.perUnit(amount: d("5.60"), qty: 1000, unit: .g), d("2.8"))
        XCTAssertEqual(UnitPrice.text(amount: d("4.20"), qty: 10, unit: .piece, currency: "SGD", state: s), "S$0.42/个")
        XCTAssertEqual(UnitPrice.text(amount: d("5.60"), qty: 1000, unit: .g, currency: "SGD", state: s), "S$2.80/斤")
        XCTAssertNil(UnitPrice.text(amount: nil, qty: 10, unit: .piece, currency: "SGD", state: s))
    }

    // 单价（规格）：Skippy 340 g，4.95 → 1.46 / 100 g；没填净含量不显示
    func testUnitPriceBySpec() throws {
        let s = try seeded()
        XCTAssertEqual(UnitPrice.specText(amount: d("4.95"), size: 340, unit: .g, currency: "SGD", state: s), "S$1.46/100 g")
        XCTAssertEqual(UnitPrice.specText(amount: d("3.20"), size: 1000, unit: .ml, currency: "SGD", state: s), "S$0.32/100 ml")
        XCTAssertEqual(UnitPrice.specText(amount: d("12"), size: 6, unit: .piece, currency: "SGD", state: s), "S$2.00/个")
        XCTAssertNil(UnitPrice.specText(amount: d("4.95"), size: nil, unit: nil, currency: "SGD", state: s))
    }

    // 补货（按用量）：current 200，lowAt 400 →「剩 200 g · 低于 400 g」；current 0 →「没了」
    func testRestockByQuantity() {
        var it = StockItem(id: "x", area: .fridge, name: "x", kind: .qty, unit: .g, deductBy: .manual, current: 200, lowAt: 400, showRestock: true)
        XCTAssertEqual(Restock.note(it, specs: []), "剩 200 g · 低于 400 g")
        it.current = 0
        XCTAssertEqual(Restock.note(it, specs: []), "没了")
        it.current = 1200; it.lowAt = 1500
        XCTAssertEqual(Restock.note(it, specs: []), "剩 1.2 kg · 低于 1.5 kg")
        it.current = 400; it.lowAt = 400
        XCTAssertNil(Restock.note(it, specs: []))                             // not below the line
        it.lowAt = nil
        XCTAssertNil(Restock.note(it, specs: []))
        let eggs = StockItem(id: "e", area: .fridge, name: "鸡蛋", kind: .qty, unit: .piece, current: 3, lowAt: 4, showRestock: true)
        XCTAssertEqual(Restock.note(eggs, specs: []), "剩 3 个 · 低于 4 个")
        XCTAssertEqual(Restock.amountText(2500, unit: .g), "2.5 kg")
        XCTAssertEqual(Restock.amountText(950, unit: .g), "950 g")
    }

    // 补货（按产品）：快没了 + 没了 →「快没了」；充足 + 没了 → 不提示；没有规格 →「还没有规格」
    func testRestockByProduct() {
        let pb = StockItem(id: "pb", area: .pantry, name: "花生酱", kind: .product, showRestock: true)
        func spec(_ s: StockStatus, _ id: String) -> StockSpec { StockSpec(id: id, itemId: "pb", spec: id, status: s) }
        XCTAssertEqual(Restock.note(pb, specs: [spec(.low, "a"), spec(.out, "b")]), "快没了")
        XCTAssertNil(Restock.note(pb, specs: [spec(.full, "a"), spec(.out, "b")]))
        XCTAssertEqual(Restock.note(pb, specs: [spec(.out, "a")]), "没了")
        XCTAssertEqual(Restock.note(pb, specs: []), "还没有规格")
    }

    // showRestock：酱油 showRestock=false、状态没了 → 不在「该补货」
    func testShowRestockOff() throws {
        var s = try seeded()
        s.specs = [StockSpec(id: "sp", itemId: "i_soy", spec: "海天生抽 500ml", status: .out)]
        XCTAssertNil(Restock.note(s.item("i_soy")!, specs: s.specs))
        XCTAssertFalse(Restock.list(area: .pantry, state: s).contains { $0.item.id == "i_soy" })
    }
}

extension FinanceState {
    static var withCurrencies: FinanceState {
        var s = FinanceState()
        s.currencies = [Currency(code: "CNY", name: "人民币", symbol: "¥", rateToBase: 1, updatedAt: ""),
                        Currency(code: "SGD", name: "新币", symbol: "S$", rateToBase: d("5.45"), updatedAt: "")]
        return s
    }
}

/// Guide step 1 acceptance: 4 currencies, 12 expense / 5 income categories, 15 stock items, 9 links.
final class SeedTests: XCTestCase {
    func testSeedContents() throws {
        let s = try seeded()
        XCTAssertEqual(s.currencies.map(\.code).sorted(), ["CAD", "CNY", "SGD", "USD"])
        XCTAssertEqual(s.currency("SGD")?.rateToBase, d("5.45"))
        XCTAssertEqual(s.currency("USD")?.rateToBase, d("7.12"))
        XCTAssertEqual(s.currency("CAD")?.rateToBase, d("5.08"))
        XCTAssertEqual(s.currency("CNY")?.symbol, "¥")
        XCTAssertEqual(s.builtInCurrencies, ["CNY", "SGD", "USD", "CAD"])
        XCTAssertEqual(s.settings, FinanceSettings(baseCurrency: "CNY", displayCurrency: "CNY"))
        XCTAssertEqual(s.categories.filter { $0.direction == .expense }.count, 12)
        XCTAssertEqual(s.categories.filter { $0.direction == .income }.count, 5)
        XCTAssertEqual(s.categories.filter { $0.direction == .expense }.sorted { $0.order < $1.order }.first?.name, "买菜")
        XCTAssertEqual(s.items.count, 15)
        XCTAssertEqual(s.items.filter { $0.area == .fridge }.count, 9)
        XCTAssertEqual(s.items.filter { $0.area == .pantry }.count, 6)
        XCTAssertTrue(s.items.filter { $0.kind == .qty }.allSatisfy { $0.current == 0 })
        XCTAssertTrue(s.specs.isEmpty)
        XCTAssertEqual(s.links.count, 9)
        XCTAssertEqual(s.prepMap.map(\.key).sorted { $0.rawValue < $1.rawValue }, [.beef, .chicken, .rice])
        XCTAssertEqual(s.prepMap.first { $0.key == .rice }?.defaultRatio, 2.5)
        XCTAssertEqual(s.activeAreas, [.fridge, .pantry])
        XCTAssertNil(s.lastCutoff)
        XCTAssertEqual(s.startedOn, "2026-11-21")
        XCTAssertTrue(s.accounts.isEmpty); XCTAssertTrue(s.entries.isEmpty); XCTAssertEqual(s.budget, Budget())
    }

    // 食材链接的 ingredientId 与 Health 的 PRP_library.json 一致；每个按用量物品最多链接一个食材
    func testLinksMatchHealthLibrary() throws {
        let s = try seeded()
        let lib = try JSONSerialization.jsonObject(with: Data(contentsOf: docs.appendingPathComponent("PRP_library.json"))) as! [String: Any]
        let ids = Set((lib["ingredients"] as! [[String: Any]]).map { $0["id"] as! String })
        XCTAssertTrue(s.links.allSatisfy { ids.contains($0.ingredientId) })
        XCTAssertTrue(s.links.allSatisfy { s.item($0.itemId) != nil })
        XCTAssertTrue(s.items.filter { $0.deductBy == .meal }.allSatisfy { i in s.links.contains { $0.itemId == i.id } })
    }

    // 种子后补货：按用量全是 0，产品没有规格（用户确认 2026-11-21：冰箱 9、厨柜 5，酱油不提示）
    func testRestockAfterSeed() throws {
        let s = try seeded()
        XCTAssertEqual(Restock.list(area: .fridge, state: s).count, 9)
        XCTAssertEqual(Restock.list(area: .pantry, state: s).count, 5)
        XCTAssertEqual(Restock.list(area: .pantry, state: s).first { $0.item.id == "i_pb" }?.note, "还没有规格")
        XCTAssertEqual(Restock.list(area: .fridge, state: s).first { $0.item.id == "i_egg" }?.note, "没了")
    }

    func testBadSeedIsRejected() {
        XCTAssertThrowsError(try FinanceSeed.changes(Data("{}".utf8), today: "2026-11-21", now: "x"))
        let noRate = #"{"type":"prp_finance_seed","schemaVersion":1,"settings":{"baseCurrency":"CNY","displayCurrency":"CNY"},"currencies":[{"code":"JPY","name":"日元","symbol":"¥"}],"categories":[],"stock":{"items":[],"ingredientLinks":[],"prepMap":{},"activeAreas":[]}}"#
        XCTAssertThrowsError(try FinanceSeed.changes(Data(noRate.utf8), today: "2026-11-21", now: "x"))
    }
}
