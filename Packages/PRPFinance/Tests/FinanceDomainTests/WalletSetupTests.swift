import XCTest
import FinanceModel
import FinanceDomain

private let now = "2026-11-21T10:00:00+08:00"

/// Guide「规则清单与测试用例 → 账户、分类、币种」+ step 2 acceptance.
final class CurrencyTests: XCTestCase {
    // 添加币种 JPY 不填汇率 →「请先填写有效汇率」；填了后账户和记账都能选 JPY
    func testAddCurrencyNeedsRate() throws {
        let s = try seeded()
        XCTAssertEqual(CurrencyRules.add(code: "JPY", name: "日元", symbol: "¥", rate: nil, state: s, now: now).failureText, "请先填写有效汇率")
        XCTAssertEqual(CurrencyRules.add(code: "JPY", name: "日元", symbol: "¥", rate: 0, state: s, now: now).failureText, "请先填写有效汇率")
        XCTAssertEqual(CurrencyRules.add(code: "JP", name: "日元", symbol: "¥", rate: d("0.048"), state: s, now: now).failureText,
                       "币种代码是 3 个英文字母")
        XCTAssertEqual(CurrencyRules.add(code: "sgd", name: "新币", symbol: "S$", rate: d("5"), state: s, now: now).failureText, "已有 SGD")
        XCTAssertEqual(CurrencyRules.add(code: "JPY", name: " ", symbol: "¥", rate: d("0.048"), state: s, now: now).failureText, "请填写名称")

        let after = s.applying(try CurrencyRules.add(code: "jpy", name: "日元", symbol: "", rate: d("0.048"), state: s, now: now).get())
        XCTAssertEqual(after.currency("JPY")?.rateToBase, d("0.048"))
        XCTAssertEqual(after.currency("JPY")?.symbol, "JPY ")
        XCTAssertEqual(CurrencyRules.choices(state: after).map(\.code), ["CNY", "SGD", "USD", "CAD", "JPY"])
        var draft = AccountDraft(type: .bank, institution: "Mizuho", openingDate: "2026-11-21")
        draft.balances = ["JPY": d("50000")]
        let acc = after.applying(try AccountRules.save(draft, state: after, newId: { "a_\($0)" }).get())
        XCTAssertEqual(acc.account("a_JPY")?.currency, "JPY")
    }

    // 删除有账单的币种 → 不可删（删除按钮不显示）；种子里的币种不可删；未被使用的新币种可删
    func testDeleteCurrency() throws {
        var s = try seeded()
        s = s.applying(try CurrencyRules.add(code: "JPY", name: "日元", symbol: "¥", rate: d("0.048"), state: s, now: now).get())
        XCTAssertTrue(CurrencyRules.canDelete("JPY", state: s))
        XCTAssertFalse(CurrencyRules.canDelete("SGD", state: s))                 // came with the seed
        XCTAssertFalse(CurrencyRules.canDelete("CNY", state: s))
        withAccount(&s, id: "cmb", currency: "CNY")
        s.entries = [entry("e1", .expense, "cat_shopping", account: "cmb", "1000", "JPY", accountAmount: "48")]
        XCTAssertFalse(CurrencyRules.canDelete("JPY", state: s))                 // used by an entry
        XCTAssertEqual(CurrencyRules.delete("JPY", state: s).failureText, "JPY 已被账户或账单使用，不能删除")
        s.entries = []
        withAccount(&s, id: "mz", currency: "JPY")
        XCTAssertFalse(CurrencyRules.canDelete("JPY", state: s))                 // used by an account
        s.accounts.removeAll { $0.id == "mz" }
        s.settings.displayCurrency = "JPY"
        XCTAssertFalse(CurrencyRules.canDelete("JPY", state: s))                 // shown as display currency
        s.settings.displayCurrency = "CNY"
        XCTAssertNil(s.applying(try CurrencyRules.delete("JPY", state: s).get()).currency("JPY"))
    }

    func testRates() throws {
        let s = try seeded()
        XCTAssertEqual(CurrencyRules.setRates(["SGD": d("5.5"), "USD": nil], state: s, now: now).failureText, "请输入有效汇率")
        XCTAssertEqual(CurrencyRules.setRates(["SGD": d("-1")], state: s, now: now).failureText, "请输入有效汇率")
        let after = s.applying(try CurrencyRules.setRates(["SGD": d("5.5")], state: s, now: "2026-11-22T09:00:00+08:00").get())
        XCTAssertEqual(after.currency("SGD")?.rateToBase, d("5.5"))
        XCTAssertEqual(after.currency("SGD")?.updatedAt, "2026-11-22T09:00:00+08:00")
        XCTAssertEqual(after.currency("USD")?.rateToBase, d("7.12"))
        XCTAssertEqual(CurrencyRules.flag("SGD"), "🇸🇬")
        XCTAssertEqual(CurrencyRules.flag("CNY"), "🇨🇳")
        XCTAssertEqual(after.applying(CurrencyRules.setDisplay("USD")).settings.displayCurrency, "USD")
        XCTAssertEqual(CurrencyRules.summary(state: s), "4 个币种 · 1 SGD = 5.45 CNY")
    }
}

final class CategoryTests: XCTestCase {
    // 删除有 102 笔账单的「餐饮」→ 第一次点变「有 102 笔，再点删除」；删后历史账单仍显示「餐饮」
    func testDeleteUsedCategory() throws {
        var s = try seeded()
        withAccount(&s, id: "dbs", currency: "SGD")
        s.entries = (0..<102).map { entry("e\($0)", .expense, "cat_dining", account: "dbs", "5", "SGD") }
        s.budget.weeklyByCategory["cat_dining"] = Money(amount: 220, currency: "SGD")
        XCTAssertEqual(CategoryRules.usage("cat_dining", state: s), 102)
        XCTAssertEqual(CategoryRules.delete("cat_dining", confirmed: false, state: s), .confirm("有 102 笔，再点删除"))
        guard case .done(let c) = CategoryRules.delete("cat_dining", confirmed: true, state: s) else { return XCTFail() }
        let after = s.applying(c)
        XCTAssertEqual(after.category("cat_dining")?.archived, true)              // 删除 = 归档
        XCTAssertFalse(CategoryRules.active(.expense, state: after).contains { $0.id == "cat_dining" })
        XCTAssertEqual(CategoryRules.name("cat_dining", state: after), "餐饮")
        XCTAssertEqual(after.entries.count, 102)
        XCTAssertNil(after.budget.weeklyByCategory["cat_dining"])                 // its budget goes too
        // unused: no confirmation step
        guard case .done = CategoryRules.delete("cat_study", confirmed: false, state: s) else { return XCTFail() }
    }

    // 新增同名分类 → 拒绝；只剩一个分类时删除 → 拒绝
    func testAddAndLastCategory() throws {
        var s = try seeded()
        XCTAssertEqual(CategoryRules.add(name: "餐饮", icon: "🍜", direction: .expense, state: s, newId: "c1").failureText, "已有这个分类")
        XCTAssertEqual(CategoryRules.add(name: " ", icon: "🐶", direction: .expense, state: s, newId: "c1").failureText, "请填写分类名")
        let c = try CategoryRules.add(name: "宠物", icon: "", direction: .expense, state: s, newId: "c1").get()
        XCTAssertEqual(c.categories, [FinanceCategory(id: "c1", name: "宠物", icon: "🏷️", direction: .expense, order: 12)])
        XCTAssertNoThrow(try CategoryRules.add(name: "工资", icon: "💼", direction: .expense, state: s, newId: "c2").get())   // other direction
        for x in CategoryRules.active(.income, state: s).dropFirst() {
            s.categories[s.categories.firstIndex { $0.id == x.id }!].archived = true
        }
        XCTAssertEqual(CategoryRules.active(.income, state: s).count, 1)
        XCTAssertEqual(CategoryRules.delete("cat_salary", confirmed: true, state: s), .refused("至少保留一个分类"))
        // a deleted name can be used again
        var arch = try seeded()
        arch.categories[arch.categories.firstIndex { $0.id == "cat_fun" }!].archived = true
        XCTAssertNoThrow(try CategoryRules.add(name: "娱乐", icon: "🎮", direction: .expense, state: arch, newId: "c3").get())
        XCTAssertEqual(CategoryRules.summary(state: s), "支出 12 · 收入 1")
    }
}

final class AccountTests: XCTestCase {
    // 添加账户的类型选项 → 只有银行卡、现金
    func testTypeChoices() {
        XCTAssertEqual(AccountRules.typeChoices, [.bank, .cash])
        XCTAssertEqual(AccountRules.typeName(.bank), "银行卡")
        XCTAssertEqual(AccountRules.typeName(.cash), "现金")
    }

    func testSaveCard() throws {
        let s = try seeded()
        var d = AccountDraft(type: .bank, institution: "星展银行 DBS", name: "多币种账户", openingDate: "2026-11-01")
        d.balances = ["SGD": d_("9000"), "USD": d_("2500")]
        let after = s.applying(try AccountRules.save(d, state: s, newId: { "dbs_\($0)" }).get())
        XCTAssertEqual(after.accounts.map(\.currency).sorted(), ["SGD", "USD"])
        XCTAssertTrue(after.accounts.allSatisfy { $0.institution == "星展银行 DBS" && $0.name == "多币种账户" && $0.openingDate == "2026-11-01" })
        XCTAssertEqual(after.account("dbs_USD")?.openingBalance, d_("2500"))

        var bad = d; bad.institution = " "
        XCTAssertEqual(AccountRules.save(bad, state: s, newId: { $0 }).failureText, "请填写名称")
        bad = d; bad.balances = [:]
        XCTAssertEqual(AccountRules.save(bad, state: s, newId: { $0 }).failureText, "至少选择一个币种")
        bad = d; bad.balances["SGD"] = d_("2000000000")
        XCTAssertEqual(AccountRules.save(bad, state: s, newId: { $0 }).failureText, "请输入有效金额")
        bad = d; bad.openingDate = "2026-13-01"
        XCTAssertEqual(AccountRules.save(bad, state: s, newId: { $0 }).failureText, "请选择开始日期")

        // edit: a currency account that has entries cannot be removed; one without can
        var used = after
        used.entries = [entry("e1", .expense, "cat_fun", account: "dbs_USD", "15.99", "USD")]
        var edit = AccountDraft(card: AccountRules.cards(state: used)[0], state: used)
        edit.balances.removeValue(forKey: "USD")
        XCTAssertEqual(AccountRules.save(edit, state: used, newId: { $0 }).failureText, "USD 账户还有账单，不能移除")
        edit = AccountDraft(card: AccountRules.cards(state: after)[0], state: after)
        edit.balances.removeValue(forKey: "USD"); edit.name = "储蓄"
        let edited = after.applying(try AccountRules.save(edit, state: after, newId: { $0 }).get())
        XCTAssertEqual(edited.accounts.map(\.id), ["dbs_SGD"])
        XCTAssertEqual(edited.account("dbs_SGD")?.name, "储蓄")
    }

    func testCardsAndNetWorth() throws {
        var s = try seeded()
        for (id, inst, name, type, cur, bal) in [("cmb", "招商银行", "储蓄卡", AccountType.bank, "CNY", "42000"),
                                                 ("dbs_s", "星展银行 DBS", "多币种账户", .bank, "SGD", "9000"),
                                                 ("dbs_u", "星展银行 DBS", "多币种账户", .bank, "USD", "2500"),
                                                 ("cash_s", "现金", "钱包", .cash, "SGD", "100")] {
            s.accounts.append(Account(id: id, institution: inst, name: name, accountType: type, currency: cur,
                                      openingBalance: d(bal), openingDate: "2026-11-01"))
        }
        let cards = AccountRules.cards(state: s)
        XCTAssertEqual(cards.map(\.institution), ["招商银行", "星展银行 DBS", "现金"])
        XCTAssertEqual(cards[1].accounts.map(\.currency), ["SGD", "USD"])
        XCTAssertEqual(cards[1].total, d("9000") * d("5.45") + d("2500") * d("7.12"))   // display CNY
        XCTAssertTrue(cards[0].single)
        XCTAssertEqual(AccountRules.groups(state: s).map(\.title), ["银行卡 · 2", "现金 · 1"])

        var n = AccountRules.netWorth(state: s)
        XCTAssertNil(n.overdraft)                                                   // no negative balance → no 透支
        XCTAssertEqual(n.total, d("42000") + d("49050") + d("17800") + d("545"))
        XCTAssertEqual(n.distribution.map(\.title), ["星展银行 DBS", "招商银行", "现金"])
        // a negative balance shows 透支
        s.entries = [entry("e1", .expense, "cat_fun", account: "cash_s", "150", "SGD")]
        n = AccountRules.netWorth(state: s)
        XCTAssertEqual(n.overdraft, d("50") * d("5.45"))
        XCTAssertEqual(n.assets, d("42000") + d("49050") + d("17800"))
    }

    func testDeleteCard() throws {
        var s = try seeded()
        withAccount(&s, id: "a", currency: "SGD"); withAccount(&s, id: "b", currency: "CNY")
        s.accounts[1].institution = "Other"
        s.entries = [entry("e1", .expense, "cat_fun", account: "a", "1", "SGD"), entry("e2", .income, "cat_salary", account: "a", "9", "SGD")]
        XCTAssertEqual(AccountRules.delete(["a"], confirmed: true, state: s), .refused("该账户有 2 笔账单，暂不能删除"))
        XCTAssertEqual(AccountRules.delete(["b"], confirmed: false, state: s), .confirm("再点一次确认删除"))
        guard case .done(let c) = AccountRules.delete(["b"], confirmed: true, state: s) else { return XCTFail() }
        XCTAssertNil(s.applying(c).account("b"))
        s.entries = []; s.accounts.removeAll { $0.id == "b" }
        XCTAssertEqual(AccountRules.delete(["a"], confirmed: true, state: s), .refused("至少保留一个账户"))
    }
}

final class BudgetSettingTests: XCTestCase {
    func testSaveBudgetInDisplayCurrency() throws {
        var s = try seeded()
        s.settings.displayCurrency = "SGD"
        let values: [String: Decimal?] = ["cat_grocery": d("120"), "cat_dining": d("220"), "cat_transport": d("60"), "cat_shopping": d("150"),
                                          "cat_daily": d("40"), "cat_fun": d("60"), "cat_home": nil, "cat_gift": d("0")]
        let after = s.applying(try BudgetRules.save(values, state: s).get())
        XCTAssertEqual(after.budget.weeklyByCategory.count, 6)                      // empty and 0 = no budget
        XCTAssertEqual(after.budget.weeklyByCategory["cat_grocery"], Money(amount: 120, currency: "SGD"))
        XCTAssertEqual(BudgetRules.summary(state: after), "每周 S$650 · 6 个分类")
        XCTAssertEqual(BudgetRules.summary(state: s), "未设置")
        XCTAssertEqual(BudgetRules.preview(values, state: s), BudgetPreview(weekly: "S$650.00", monthly: "S$2,786"))
        XCTAssertEqual(BudgetRules.save(["cat_grocery": d("-1")], state: s).failureText, "请输入有效金额")
    }
}

private func d_(_ s: String) -> Decimal { Decimal(string: s)! }
