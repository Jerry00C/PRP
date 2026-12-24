import XCTest
import FinanceModel
import FinanceDomain

private let today = "2026-11-21"      // Saturday

private func bill(_ id: String, _ dir: EntryDirection, _ cat: String, _ account: String, _ amount: String, _ cur: String,
                  accountAmount: String? = nil, on date: String, at time: String = "12:00", note: String? = nil,
                  lines: [EntryLine]? = nil) -> Entry {
    let iso = "\(date)T\(time):00+08:00"
    return Entry(id: id, direction: dir, categoryId: cat, accountId: account, amount: d(amount), currency: cur,
                 accountAmount: d(accountAmount ?? amount), occurredAt: iso, createdAt: iso, updatedAt: iso, note: note, lines: lines)
}

/// Display CNY. DBS has an SGD and a USD account (one card); 招商银行 CNY; 现金 SGD.
private func books() throws -> FinanceState {
    var s = try seeded()
    s.accounts = [
        Account(id: "dbs_sgd", institution: "星展银行 DBS", name: "多币种账户", accountType: .bank, currency: "SGD", openingBalance: 1000, openingDate: "2026-11-01"),
        Account(id: "dbs_usd", institution: "星展银行 DBS", name: "多币种账户", accountType: .bank, currency: "USD", openingBalance: 200, openingDate: "2026-11-01"),
        Account(id: "cmb", institution: "招商银行", name: "储蓄卡", accountType: .bank, currency: "CNY", openingBalance: 5000, openingDate: "2026-10-01"),
        Account(id: "cash", institution: "现金", accountType: .cash, currency: "SGD", openingBalance: 50, openingDate: "2026-11-01"),
    ]
    s.entries = [
        bill("e1", .expense, "cat_grocery", "dbs_sgd", "30", "SGD", on: "2026-11-18", note: "FairPrice 超市",
             lines: [EntryLine(itemId: "i_egg", amount: 10, qty: 10), EntryLine(itemId: "i_oats", amount: 15, qty: 1000)]),
        bill("e2", .expense, "cat_grocery", "cash", "12", "SGD", on: "2026-11-19", note: "菜市场, 早上"),
        bill("e3", .expense, "cat_dining", "dbs_sgd", "20", "SGD", on: "2026-11-19", note: "超市 熟食"),
        bill("e4", .expense, "cat_shopping", "dbs_usd", "59", "USD", on: "2026-11-20", note: "Amazon",
             lines: [EntryLine(itemId: "i_pb", amount: 59, spec: "Skippy 颗粒 340g", status: .full)]),
        bill("e5", .income, "cat_salary", "cmb", "8000", "CNY", on: "2026-11-15"),
        bill("e6", .expense, "cat_grocery", "cmb", "100", "CNY", on: "2026-10-20"),
        bill("e7", .expense, "cat_fun", "cmb", "30", "USD", accountAmount: "213.60", on: "2026-11-21", at: "20:15"),
    ]
    return s
}

private func ids(_ l: BillList) -> [String] { l.days.flatMap { $0.rows.map(\.id) } }

/// Guide「规则清单与测试用例 → 账单与导出」 + Spec 钱袋「首页 / 账单 / 统计 / 导出」.
final class BillsTests: XCTestCase {
    // 筛选 支出 + 买菜，再搜「超市」→ 只剩备注含超市的买菜支出；「筛选 · 2」
    func testFilterAndSearch() throws {
        let s = try books()
        var q = BillQuery()
        q.direction = .expense; q.categoryNames = ["买菜"]
        XCTAssertEqual(ids(Bills.list(q, state: s, today: today)), ["e2", "e1"])
        XCTAssertEqual(Bills.filterCount(q), 2)
        XCTAssertEqual(Bills.filterButton(q), "筛选 · 2")
        XCTAssertEqual(Bills.filterButton(BillQuery()), "筛选")
        q.text = "超市"
        XCTAssertEqual(ids(Bills.list(q, state: s, today: today)), ["e1"])

        var all = BillQuery()
        all.text = "skippy"; XCTAssertEqual(ids(Bills.list(all, state: s, today: today)), ["e4"])       // 规格名
        all.text = "鸡蛋"; XCTAssertEqual(ids(Bills.list(all, state: s, today: today)), ["e1"])         // 物品名
        all.text = "餐饮"; XCTAssertEqual(ids(Bills.list(all, state: s, today: today)), ["e3"])         // 分类
        all.text = "FAIRPRICE"; XCTAssertEqual(ids(Bills.list(all, state: s, today: today)), ["e1"])    // 备注，不分大小写
        all.text = "  "; XCTAssertEqual(ids(Bills.list(all, state: s, today: today)).count, 6)

        // 清除筛选: 收支、分类、账户范围; search and time stay
        q.scope = .account("cash")
        XCTAssertTrue(Bills.hasFilter(q))
        let c = Bills.clearFilters(q)
        XCTAssertEqual(c.text, "超市"); XCTAssertNil(c.direction); XCTAssertEqual(c.categoryNames, []); XCTAssertEqual(c.scope, .all)
        XCTAssertFalse(Bills.hasFilter(c))
    }

    func testFilterCategories() throws {
        let s = try books()
        let all = Bills.filterCategories(nil, state: s).map(\.name)
        XCTAssertEqual(all.count, 16)                              // 12 + 5, 「其他」 once
        XCTAssertEqual(all.filter { $0 == "其他" }.count, 1)
        XCTAssertEqual(Bills.filterCategories(.income, state: s).map(\.name), ["工资", "奖金", "理财", "红包", "其他"])
        // choosing 收入 drops picked expense-only names
        XCTAssertEqual(Bills.keptNames(["买菜", "工资", "其他"], direction: .income, state: s), ["工资", "其他"])
        // 「其他」 matches both directions when 全部
        var s2 = s
        s2.entries.append(bill("o1", .income, "cat_other_in", "cmb", "5", "CNY", on: "2026-11-02"))
        s2.entries.append(bill("o2", .expense, "cat_other_out", "cmb", "6", "CNY", on: "2026-11-03"))
        var q = BillQuery(); q.categoryNames = ["其他"]
        XCTAssertEqual(ids(Bills.list(q, state: s2, today: today)), ["o2", "o1"])
    }

    // 账户范围选「星展 DBS」/「DBS · USD」→ 该银行所有币种 / 只该币种账户
    func testAccountScope() throws {
        let s = try books()
        let dbs = AccountRules.cards(state: s).first { $0.institution == "星展银行 DBS" }!.id
        var q = BillQuery()
        q.scope = .card(dbs)
        XCTAssertEqual(ids(Bills.list(q, state: s, today: today)), ["e4", "e3", "e1"])
        q.scope = .account("dbs_usd")
        XCTAssertEqual(ids(Bills.list(q, state: s, today: today)), ["e4"])
        XCTAssertEqual(Bills.filterCount(q), 0)                   // the scope has its own button

        XCTAssertEqual(Scope.label(.all, state: s), "全部账户")
        XCTAssertEqual(Scope.label(.card(dbs), state: s), "星展银行 DBS")
        XCTAssertEqual(Scope.label(.account("dbs_usd"), state: s), "星展银行 DBS · USD")
        XCTAssertEqual(Scope.icon(.card(dbs), state: s), "🏦")
        XCTAssertEqual(Scope.icon(.account("cash"), state: s), "💵")

        let opts = Scope.options(state: s)
        XCTAssertEqual(opts.map(\.title), ["全部账户", "招商银行", "星展银行 DBS", "SGD 账户", "USD 账户", "现金"])
        XCTAssertEqual(opts.map(\.indented), [false, false, false, true, true, false])
        XCTAssertEqual(opts.map(\.subtitle), ["所有银行和现金", "储蓄卡 · CNY", "多币种账户 · 这家的全部币种", "只看这个币种账户", "只看这个币种账户", "SGD"])
        XCTAssertEqual(opts[4].scope, .account("dbs_usd"))
        XCTAssertEqual(opts[1].scope, .card(AccountRules.cards(state: s).first { $0.institution == "招商银行" }!.id))
    }

    func testPeriods() {
        func r(_ p: BillPeriod, _ from: String? = nil, _ to: String? = nil) -> FinanceRange {
            var q = BillQuery(); q.period = p; q.from = from; q.to = to
            return Bills.range(q, today: today)
        }
        XCTAssertEqual(BillQuery().period, .month)                                     // 本月（默认）
        XCTAssertEqual(BillPeriod.allCases.map(\.title), ["本周", "本月", "上月", "近 3 个月", "全部", "自定义"])
        XCTAssertEqual(r(.week), FinanceRange(from: "2026-11-16", to: "2026-11-22"))
        XCTAssertEqual(r(.month), FinanceRange(from: "2026-11-01", to: "2026-11-30"))
        XCTAssertEqual(r(.lastMonth), FinanceRange(from: "2026-10-01", to: "2026-10-31"))
        XCTAssertEqual(r(.last3Months), FinanceRange(from: "2026-08-24", to: "2026-11-21"))
        XCTAssertTrue(r(.all).contains("1999-01-01") && r(.all).contains("2099-12-31"))
        XCTAssertEqual(r(.custom, "2026-11-20", "2026-11-10"), FinanceRange(from: "2026-11-10", to: "2026-11-20"))   // swapped
        XCTAssertTrue(r(.custom, "2026-11-10").contains("2030-01-01"))
        XCTAssertEqual(Bills.range(BillQuery(), today: "2026-01-15").from, "2026-01-01")
        var q = BillQuery(); q.period = .lastMonth
        XCTAssertEqual(Bills.range(q, today: "2026-01-15"), FinanceRange(from: "2025-12-01", to: "2025-12-31"))
    }

    // 汇总、按天分组（组头只算列表里的支出）、行
    func testListDaysAndRows() throws {
        let s = try books()
        let l = Bills.list(BillQuery(), state: s, today: today)
        XCTAssertEqual(l.count, 6)
        XCTAssertEqual(l.expense, d("971.58"))                    // 163.5 + 65.4 + 109 + 420.08 + 213.6 (CNY)
        XCTAssertEqual(l.income, 8000)
        XCTAssertEqual(Bills.summaryText(l, state: s).map(\.value), ["6", "¥972", "¥8,000"])
        XCTAssertEqual(l.days.map(\.title), ["今天 · 周六", "昨天 · 周五", "前天 · 周四", "11月18日 · 周三", "11月15日 · 周日"])
        XCTAssertEqual(l.days[2].rows.map(\.id), ["e3", "e2"])
        XCTAssertEqual(l.days[2].spentText, "支出 ¥174.40")
        XCTAssertEqual(l.days[4].spentText, "支出 ¥0.00")
        XCTAssertFalse(l.truncated)

        var q = BillQuery(); q.categoryNames = ["买菜"]
        XCTAssertEqual(Bills.list(q, state: s, today: today).days.first { $0.date == "2026-11-19" }?.spentText, "支出 ¥65.40")

        let rows = Dictionary(uniqueKeysWithValues: l.days.flatMap(\.rows).map { ($0.id, $0) })
        XCTAssertEqual(rows["e1"]?.title, "FairPrice 超市")
        XCTAssertEqual(rows["e1"]?.icon, "🥬")
        XCTAssertEqual(rows["e1"]?.subtitle, "星展银行 DBS · SGD · 12:00 · 冰箱 + 厨柜")
        XCTAssertEqual(rows["e1"]?.amount, "-S$30.00")
        XCTAssertNil(rows["e1"]?.accountAmount)
        XCTAssertEqual(rows["e7"]?.title, "娱乐")                  // no note → category
        XCTAssertEqual(rows["e7"]?.subtitle, "招商银行 · CNY · 20:15")
        XCTAssertEqual(rows["e7"]?.amount, "-US$30.00")
        XCTAssertEqual(rows["e7"]?.accountAmount, "计入 -¥213.60")
        XCTAssertEqual(rows["e5"]?.amount, "+¥8,000.00")
        XCTAssertTrue(rows["e5"]!.income)
        // inside an account: currency · day · time instead of the account
        XCTAssertEqual(Bills.row(s.entries[0], state: s, today: today, showAccount: false).subtitle, "SGD · 11月18日 · 周三 · 12:00 · 冰箱 + 厨柜")

        XCTAssertEqual(Bills.list(BillQuery(text: "没有这个"), state: s, today: today).count, 0)
    }

    // 最多显示 300 笔
    func testAtMost300() throws {
        var s = try books()
        s.entries = (0..<301).map { bill(String(format: "x%03d", $0), .expense, "cat_daily", "cmb", "1", "CNY", on: "2026-11-10") }
        let l = Bills.list(BillQuery(), state: s, today: today)
        XCTAssertEqual(l.count, 301)
        XCTAssertEqual(l.days.flatMap(\.rows).count, 300)
        XCTAssertTrue(l.truncated)
        XCTAssertEqual(l.expense, 301)                           // the summary still counts all of them
    }

    func testDetailAndDelete() throws {
        let s = try books()
        let e1 = Bills.detail(s.entries[0], state: s, today: today)
        XCTAssertEqual(e1.title, "🥬 FairPrice 超市")
        XCTAssertEqual(e1.direction, "支出")
        XCTAssertEqual(e1.amount, "-S$30.00")
        XCTAssertEqual(e1.rows.map(\.label), ["分类", "账户", "日期", "区域", "· 鸡蛋", "· 燕麦"])
        XCTAssertEqual(e1.rows.map(\.value), ["买菜", "星展银行 DBS · SGD", "11月18日 · 周三 · 12:00", "冰箱 + 厨柜", "10 个 · S$10.00", "1 kg · S$15.00"])
        let e4 = Bills.detail(s.entries[3], state: s, today: today)
        XCTAssertEqual(e4.rows.last?.value, "Skippy 颗粒 340g · US$59.00")
        let e7 = Bills.detail(s.entries[6], state: s, today: today)
        XCTAssertEqual(e7.rows.map(\.label), ["分类", "账户", "日期", "计入账户"])
        XCTAssertEqual(e7.rows[3].value, "-¥213.60")

        XCTAssertEqual(Bills.delete("e1", confirmed: false, state: s), .confirm("再点一次确认删除"))
        guard case .done(let c) = Bills.delete("e1", confirmed: true, state: s) else { return XCTFail() }
        XCTAssertEqual(c.deleteEntryIds, ["e1"])
        XCTAssertEqual(s.applying(c).entries.count, 6)
    }

    // 首页两个 tab：分类预算（本周）、最近账单（10 笔）
    func testHomeTabs() throws {
        var s = try books()
        XCTAssertEqual(HomeTabs.categoryBudgets(state: s, today: today), [])            // → 「还没有设分类预算。」
        s.budget.weeklyByCategory = ["cat_dining": Money(amount: 220, currency: "SGD"), "cat_grocery": Money(amount: 120, currency: "SGD")]
        let rows = HomeTabs.categoryBudgets(state: s, today: today)
        XCTAssertEqual(rows.map(\.name), ["买菜", "餐饮"])                               // category order
        XCTAssertEqual(rows[0].icon, "🥬")
        XCTAssertEqual(rows[0].spentText, "¥229 / ¥654")                                 // 228.9 / 120 SGD
        XCTAssertEqual(rows[0].footText, "剩余 ¥425 · 本月自动 ¥2,803")                  // 654 ÷ 7 × 30
        XCTAssertEqual(rows[0].level, .normal)
        XCTAssertEqual(rows[0].ratio, 228.9 / 654, accuracy: 0.0001)
        s.budget.weeklyByCategory["cat_dining"] = Money(amount: 20, currency: "SGD")    // spent 109 of 109 → yellow
        XCTAssertEqual(HomeTabs.categoryBudgets(state: s, today: today)[1].level, .warning)
        s.budget.weeklyByCategory["cat_dining"] = Money(amount: 15, currency: "SGD")    // 109 of 81.75 → 超支
        let over = HomeTabs.categoryBudgets(state: s, today: today)[1]
        XCTAssertEqual(over.level, .over)
        XCTAssertEqual(over.footText, "超支 ¥27 · 本月自动 ¥350")
        XCTAssertEqual(over.ratio, 1)

        let recent = HomeTabs.recent(state: s, today: today)
        XCTAssertEqual(recent.flatMap(\.rows).map(\.id), ["e7", "e4", "e3", "e2", "e1", "e5", "e6"])
        XCTAssertEqual(recent.last?.title, "10月20日 · 周二")
        s.entries += (0..<5).map { bill("z\($0)", .expense, "cat_daily", "cmb", "1", "CNY", on: "2026-11-21", at: "21:0\($0)") }
        XCTAssertEqual(HomeTabs.recent(state: s, today: today).flatMap(\.rows).count, 10)
    }

    // 账户详情：每个币种本月收支 + 这张卡的最近账单（12 笔）
    func testAccountDetail() throws {
        let s = try books()
        let dbs = AccountRules.cards(state: s).first { $0.institution == "星展银行 DBS" }!
        XCTAssertEqual(Bills.monthFlow("dbs_sgd", state: s, today: today), "本月收 S$0.00 · 支 S$50.00")
        XCTAssertEqual(Bills.monthFlow("dbs_usd", state: s, today: today), "本月收 US$0.00 · 支 US$59.00")
        XCTAssertEqual(Bills.recent(scope: .card(dbs.id), state: s, limit: 12).map(\.id), ["e4", "e3", "e1"])
    }
}

/// Spec 钱袋「统计」.
final class StatsTests: XCTestCase {
    func testAllAccountsThisMonth() throws {
        let s = try books()
        let v = Stats.view(scope: .all, period: .month, state: s, today: today)
        XCTAssertEqual(StatsPeriod.allCases.map(\.title), ["本月", "上月", "今年"])
        XCTAssertEqual(v.currency, "CNY")
        XCTAssertEqual(v.expense, d("971.58")); XCTAssertEqual(v.income, 8000); XCTAssertEqual(v.net, d("7028.42"))
        XCTAssertEqual(v.caption, "全部账户 · 以 🇨🇳 CNY 显示，其他币种按汇率折算")
        XCTAssertEqual(v.months.map(\.label), ["6月", "7月", "8月", "9月", "10月", "11月"])
        XCTAssertEqual(v.months.map(\.value), [0, 0, 0, 0, 100, d("971.58")])
        XCTAssertEqual(v.months.map(\.highlighted), [false, false, false, false, false, true])
        XCTAssertEqual(v.categories.map(\.name), ["购物", "买菜", "娱乐", "餐饮"])
        XCTAssertEqual(v.categories.map(\.value), [d("420.08"), d("228.9"), d("213.6"), 109])
        XCTAssertEqual(v.categories[0].share, 420.08 / 971.58, accuracy: 0.0001)
        XCTAssertEqual(Stats.percent(v.categories[0].share), "43.2%")
        for (b, x) in zip(v.ranking.map(\.bar), [1, 228.9 / 420.08, 213.6 / 420.08, 109 / 420.08]) { XCTAssertEqual(b, x, accuracy: 0.0001) }
        XCTAssertEqual(v.accountsTitle, "各账户分析")
        XCTAssertEqual(v.accounts.map(\.accountId), ["dbs_usd", "dbs_sgd", "cmb", "cash"])       // by expense in CNY
    }

    func testRankingAndDonutKeepTopFive() throws {
        var s = try books()
        for (i, c) in ["cat_transport", "cat_daily", "cat_home"].enumerated() {
            s.entries.append(bill("t\(i)", .expense, c, "cmb", "\(i + 1)", "CNY", on: "2026-11-05"))
        }
        let v = Stats.view(scope: .all, period: .month, state: s, today: today)
        XCTAssertEqual(v.categories.count, 7)
        XCTAssertEqual(v.ranking.count, 5)
        XCTAssertEqual(v.donut.map(\.name), ["购物", "买菜", "娱乐", "餐饮", "居家", "其余分类"])
        XCTAssertEqual(v.donut.last?.value, 3)                                                    // 1 + 2
        XCTAssertEqual(v.legend.count, 5)
    }

    func testLastMonthAndYear() throws {
        let s = try books()
        let pm = Stats.view(scope: .all, period: .lastMonth, state: s, today: today)
        XCTAssertEqual(pm.expense, 100)
        XCTAssertEqual(pm.categories.map(\.name), ["买菜"])
        XCTAssertEqual(pm.months.map(\.highlighted), [false, false, false, false, true, false])
        XCTAssertEqual(pm.caption, "全部账户 · 以 🇨🇳 CNY 显示")                               // only CNY entries
        XCTAssertEqual(Stats.view(scope: .all, period: .year, state: s, today: today).expense, d("1071.58"))
        XCTAssertEqual(Stats.view(scope: .all, period: .month, state: s, today: "2026-03-10").months.first?.label, "10月")
    }

    // 选了一个币种账户：用该账户的币种显示（不折算），写当前余额；右上角显示币种不变
    func testOneAccount() throws {
        let s = try books()
        let v = Stats.view(scope: .account("dbs_usd"), period: .month, state: s, today: today)
        XCTAssertEqual(v.currency, "USD")
        XCTAssertEqual(v.expense, 59)
        XCTAssertEqual(v.caption, "星展银行 DBS · USD · 以 🇺🇸 USD 显示 · 当前余额 US$141.00")
        XCTAssertNil(v.accountsTitle)
        XCTAssertEqual(v.categories.map(\.value), [59])
        XCTAssertEqual(s.settings.displayCurrency, "CNY")
        // a card with only one account counts as that account
        let cmb = AccountRules.cards(state: s).first { $0.institution == "招商银行" }!
        let c = Stats.view(scope: .card(cmb.id), period: .month, state: s, today: today)
        XCTAssertEqual(c.caption, "招商银行 · 以 🇨🇳 CNY 显示 · 当前余额 ¥12,686.40")              // 5000 + 8000 − 100 − 213.6
        XCTAssertNil(c.accountsTitle)
    }

    func testOneCardWithTwoCurrencies() throws {
        let s = try books()
        let dbs = AccountRules.cards(state: s).first { $0.institution == "星展银行 DBS" }!
        let v = Stats.view(scope: .card(dbs.id), period: .month, state: s, today: today)
        XCTAssertEqual(v.currency, "CNY")
        XCTAssertEqual(v.expense, d("692.58"))
        XCTAssertEqual(v.caption, "星展银行 DBS · 以 🇨🇳 CNY 显示，其他币种按汇率折算")
        XCTAssertEqual(v.accountsTitle, "各币种账户分析")
        XCTAssertEqual(v.accounts.map(\.title), ["星展银行 DBS · USD", "星展银行 DBS · SGD"])
        XCTAssertEqual(v.accounts.map(\.flag), ["🇺🇸", "🇸🇬"])
        XCTAssertEqual(v.accounts.map(\.subtitle), ["收入 US$0.00 · 余额 US$141.00", "收入 S$0.00 · 余额 S$950.00"])
        XCTAssertEqual(v.accounts.map(\.amount), ["US$59.00", "S$50.00"])
        XCTAssertEqual(v.accounts.map(\.side), ["≈ ¥420.08", "≈ ¥272.50"])
        XCTAssertEqual(v.accounts[0].bar, 1)
        XCTAssertEqual(v.accounts[1].bar, 272.5 / 420.08, accuracy: 0.0001)
    }

    func testEmpty() throws {
        let v = Stats.view(scope: .all, period: .month, state: try seeded(), today: today)
        XCTAssertEqual(v.expense, 0)
        XCTAssertEqual(v.categories, [])
        XCTAssertEqual(v.caption, "全部账户 · 以 🇨🇳 CNY 显示")
        XCTAssertNil(v.accountsTitle)
    }
}

/// Spec「导出（钱袋只有导出）」.
final class FinanceExportTests: XCTestCase {
    func testPresetsAndNames() {
        XCTAssertEqual(ExportPreset.allCases.map(\.title), ["本月", "近 30 天", "近 6 个月", "全部数据"])
        XCTAssertEqual(ExportPreset.month.range(today: today).from, "2026-11-01")
        XCTAssertEqual(ExportPreset.month.range(today: today).to, today)
        XCTAssertEqual(ExportPreset.last30.range(today: today).from, "2026-10-23")
        XCTAssertEqual(ExportPreset.last180.range(today: today).from, "2026-05-26")
        XCTAssertNil(ExportPreset.all.range(today: today).from)
        XCTAssertNil(ExportPreset.all.range(today: today).to)
        XCTAssertEqual(FinanceExport.fileName(.bills, .csv, from: nil, to: nil, today: today), "PRP_bills_all_2026-11-21.csv")
        XCTAssertEqual(FinanceExport.fileName(.report, .json, from: "2026-11-01", to: "2026-11-21", today: today), "PRP_report_2026-11-01_2026-11-21.json")
        XCTAssertEqual(FinanceExport.rangeText(from: "2026-11-01", to: "2026-11-21"), "2026-11-01 — 2026-11-21")
        XCTAssertEqual(FinanceExport.rangeText(from: nil, to: nil), "全部日期")
    }

    // 导出账单 CSV：第一行中文表头、带 BOM；收支列为 支出 / 收入；跨区域账单区域列「冰箱 + 厨柜」
    func testBillsCSV() throws {
        let s = try books()
        let csv = FinanceExport.billsCSV(state: s, from: "2026-11-01", to: "2026-11-21", today: today)
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}"))
        let lines = csv.dropFirst().components(separatedBy: "\n")
        XCTAssertEqual(lines[0], "日期,时间,收支,分类,区域,备注,金额,币种,账户,计入账户金额,账户币种,折合 CNY")
        XCTAssertEqual(lines.count, 7)                                         // header + 6 (oldest first; e6 is October)
        XCTAssertEqual(lines[1], "2026-11-15,12:00,收入,工资,,,8000.00,CNY,招商银行 · CNY,8000.00,CNY,8000.00")
        XCTAssertEqual(lines[2], "2026-11-18,12:00,支出,买菜,冰箱 + 厨柜,FairPrice 超市,30.00,SGD,星展银行 DBS · SGD,30.00,SGD,163.50")
        XCTAssertEqual(lines[3], "2026-11-19,12:00,支出,买菜,,\"菜市场, 早上\",12.00,SGD,现金 · SGD,12.00,SGD,65.40")
        XCTAssertEqual(lines[6], "2026-11-21,20:15,支出,娱乐,,,30.00,USD,招商银行 · CNY,213.60,CNY,213.60")
        XCTAssertEqual(FinanceExport.quote("说 \"好\""), "\"说 \"\"好\"\"\"")
    }

    func testBillsJSON() throws {
        let s = try books()
        let data = try FinanceExport.billsJSON(state: s, from: nil, to: nil, today: today, exportedAt: "2026-11-21T21:00:00+08:00")
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(o["type"] as? String, "prp_dollar_bills")
        XCTAssertEqual(o["schemaVersion"] as? Int, 1)
        XCTAssertEqual(o["displayCurrency"] as? String, "CNY")
        XCTAssertEqual((o["rates"] as? [String: Double])?["SGD"], 5.45)
        let period = try XCTUnwrap(o["period"] as? [String: Any])
        XCTAssertTrue(period["from"] is NSNull)
        XCTAssertEqual(period["to"] as? String, today)
        let bills = try XCTUnwrap(o["bills"] as? [[String: Any]])
        XCTAssertEqual(bills.count, 7)
        XCTAssertEqual(bills[0]["date"] as? String, "2026-10-20")
        XCTAssertEqual(bills[2]["direction"] as? String, "expense")
        XCTAssertEqual(bills[2]["area"] as? String, "冰箱 + 厨柜")
        XCTAssertEqual(bills[2]["amount_CNY"] as? Double, 163.5)
        XCTAssertEqual(bills[2]["accountAmount"] as? Double, 30)
    }

    // 导出分类报表，范围 11/01–11/21 → 按周分列（周一开始）；范围 > 3 个月按月
    func testReportPeriods() throws {
        let s = try books()
        let w = FinanceExport.periods(state: s, from: "2026-11-01", to: "2026-11-21", today: today)
        XCTAssertEqual(w.unit, .week)
        XCTAssertEqual(w.list.map(\.key), ["2026-10-26", "2026-11-02", "2026-11-09", "2026-11-16"])
        XCTAssertEqual(w.list.map(\.label), ["10/26 周", "11/02 周", "11/09 周", "11/16 周"])
        XCTAssertEqual(w.list[0].to, "2026-11-01")
        XCTAssertEqual(FinanceExport.periods(state: s, from: "2026-08-22", to: today, today: today).unit, .week)   // 92 days
        let m = FinanceExport.periods(state: s, from: "2026-08-21", to: today, today: today)                      // 93 days
        XCTAssertEqual(m.unit, .month)
        XCTAssertEqual(m.list.map(\.label), ["2026-08", "2026-09", "2026-10", "2026-11"])
        XCTAssertEqual(m.list[3].to, "2026-11-30")
        // 全部: from the first bill to today
        XCTAssertEqual(FinanceExport.periods(state: s, from: nil, to: nil, today: today).list.first?.key, "2026-10-19")
    }

    func testReportRowsCSVAndJSON() throws {
        let s = try books()
        let rows = FinanceExport.report(state: s, from: "2026-11-01", to: "2026-11-21", today: today)
        XCTAssertEqual(rows.map { "\($0.direction.rawValue) \($0.category)" },
                       ["expense 购物", "expense 买菜", "expense 娱乐", "expense 餐饮", "income 工资"])
        XCTAssertEqual(rows[1].total, d("228.9")); XCTAssertEqual(rows[1].count, 2)
        XCTAssertEqual(rows[0].share, d("43.24"))
        XCTAssertEqual(rows[4].share, 100)
        XCTAssertEqual(rows[1].byPeriod["2026-11-16"], d("228.9"))
        XCTAssertEqual(rows[4].byPeriod["2026-11-09"], 8000)                  // 11/15 is a Sunday

        let csv = FinanceExport.reportCSV(state: s, from: "2026-11-01", to: "2026-11-21", today: today)
        let lines = csv.dropFirst().components(separatedBy: "\n")
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}"))
        XCTAssertEqual(lines[0], "收支,分类,合计 CNY,笔数,占比 %,10/26 周,11/02 周,11/09 周,11/16 周")
        XCTAssertEqual(lines[1], "支出,购物,420.08,1,43.24,0.00,0.00,0.00,420.08")
        XCTAssertEqual(lines[5], "收入,工资,8000.00,1,100.00,0.00,0.00,8000.00,0.00")

        let data = try FinanceExport.reportJSON(state: s, from: "2026-11-01", to: "2026-11-21", today: today, exportedAt: "x")
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(o["type"] as? String, "prp_dollar_report")
        XCTAssertEqual(o["schemaVersion"] as? Int, 1)
        XCTAssertEqual(o["periodUnit"] as? String, "week")
        XCTAssertEqual((o["periods"] as? [[String: Any]])?.count, 4)
        let by = try XCTUnwrap(o["byCategory"] as? [[String: Any]])
        XCTAssertEqual(by[0]["category"] as? String, "购物")
        XCTAssertEqual(by[0]["sharePct"] as? Double, 43.24)
        XCTAssertEqual((by[1]["byPeriod"] as? [String: Double])?["2026-11-16"], 228.9)
    }

    func testPreview() throws {
        let s = try books()
        let b = FinanceExport.preview(.bills, state: s, from: "2026-11-01", to: "2026-11-21", today: today)
        XCTAssertEqual(b.note, "2026-11-01 — 2026-11-21 · 金额折合 CNY")
        XCTAssertEqual(b.rows.map(\.label), ["账单", "支出合计", "收入合计", "标了区域"])
        XCTAssertEqual(b.rows.map(\.value), ["6 笔", "¥971.58", "¥8,000.00", "2 笔"])
        XCTAssertFalse(b.empty)
        let r = FinanceExport.preview(.report, state: s, from: "2026-11-01", to: "2026-11-21", today: today)
        XCTAssertEqual(r.note, "2026-11-01 — 2026-11-21 · 金额折合 CNY · 另有每周一列（4 列）")
        XCTAssertEqual(r.rows.first?.label, "支出 · 购物")
        XCTAssertEqual(r.rows.first?.value, "¥420 · 1 笔")
        let none = FinanceExport.preview(.bills, state: s, from: "2025-01-01", to: "2025-01-31", today: today)
        XCTAssertTrue(none.empty)
        XCTAssertEqual(none.emptyText, "这段时间没有账单")
    }
}
