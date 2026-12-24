import XCTest
import FinanceModel
import FinanceDomain

private let at = RecordClock(date: "2026-11-21", time: "20:15", iso: "2026-11-21T20:15:00+08:00")

/// A state with a DBS SGD account (sorts first → default) and a 浦发 CNY account, 6 weekly budgets in SGD, display SGD.
private func wallet() throws -> FinanceState {
    var s = try seeded()
    s.settings.displayCurrency = "SGD"
    s.accounts = [Account(id: "dbs", institution: "星展银行 DBS", name: "多币种账户", accountType: .bank, currency: "SGD",
                          openingBalance: 1000, openingDate: "2026-11-01"),
                  Account(id: "cmb", institution: "浦发银行", name: "储蓄卡", accountType: .bank, currency: "CNY",
                          openingBalance: 5000, openingDate: "2026-11-01")]
    for (c, v) in [("cat_grocery", "120"), ("cat_dining", "220"), ("cat_transport", "60"), ("cat_shopping", "150"),
                   ("cat_daily", "40"), ("cat_fun", "60")] {
        s.budget.weeklyByCategory[c] = Money(amount: d(v), currency: "SGD")
    }
    return s
}

private func typed(_ draft: EntryDraft, _ keys: String...) -> EntryDraft {
    var x = draft
    for k in keys { x = Recording.press(k, x) }
    return x
}

/// Guide「规则清单与测试用例 → 记一笔」.
final class RecordingTests: XCTestCase {
    func testDefaultsAndNoAccount() throws {
        let s = try wallet()
        let draft = Recording.newDraft(state: s, today: "2026-11-21")!
        XCTAssertEqual(draft.direction, .expense)
        XCTAssertEqual(CategoryRules.name(draft.categoryId, state: s), "买菜")        // 默认「买菜」
        XCTAssertEqual(draft.accountId, "dbs")
        XCTAssertEqual(draft.currency, "SGD")
        XCTAssertEqual(draft.amountText, "0")
        XCTAssertEqual(draft.date, "2026-11-21")
        XCTAssertNil(Recording.newDraft(state: try seeded(), today: "2026-11-21"))       // 还没有账户
        XCTAssertEqual(CategoryRules.name(Recording.setDirection(.income, draft, state: s).categoryId, state: s), "工资")
    }

    func testKeypad() {
        var x = EntryDraft(direction: .expense, categoryId: "c", accountId: "a", currency: "SGD", date: "2026-11-21")
        x = typed(x, "1", "2", ".", "5", "0", "9")                                     // two decimals at most
        XCTAssertEqual(x.amountText, "12.50")
        x = typed(x, "⌫", "⌫", "⌫", "⌫")
        XCTAssertEqual(x.amountText, "1")
        x = typed(x, "⌫"); XCTAssertEqual(x.amountText, "0")
        x = typed(x, "0", "7"); XCTAssertEqual(x.amountText, "7")
        x = typed(x, "C"); XCTAssertEqual(x.amountText, "0")
        x = typed(x, ".", "5", ".", "5"); XCTAssertEqual(x.amountText, "0.55")
        x = typed(x, "C", "9", "9", "9", "9", "9", "9", "9", "9", "9", "9"); XCTAssertEqual(x.amountText, "999999999")
        XCTAssertEqual(Recording.keys, ["1", "2", "3", "⌫", "4", "5", "6", "C", "7", "8", "9", "取消", "再记", "0", ".", "完成"])
    }

    // 金额 0 点完成 →「请输入金额」，不保存
    func testZeroAmount() throws {
        let s = try wallet()
        let draft = Recording.newDraft(state: s, today: "2026-11-21")!
        XCTAssertEqual(Recording.save(draft, state: s, clock: at, id: "e1").failure, RecordError(message: "请输入金额"))
    }

    // 跨币种：用 CNY 账户记 59 USD → 计入 420.08；切换币种时已输的金额按汇率换算；可填账户实际扣款金额
    func testCurrenciesAndAccountAmount() throws {
        let s = try wallet()
        var x = Recording.pickAccount("cmb", Recording.newDraft(state: s, today: "2026-11-21")!, state: s)
        XCTAssertEqual(x.currency, "CNY")                                               // amount 0 → follows the account
        XCTAssertEqual(Recording.conversionText(x, state: s), "🇨🇳 人民币")
        x = Recording.switchCurrency("USD", x, state: s).draft
        x = typed(x, "5", "9")
        XCTAssertEqual(Recording.conversionText(x, state: s), "≈ ¥420.08 计入 CNY 账户 · 1 USD = 7.1200 CNY")
        let e = try Recording.save(x, state: s, clock: at, id: "e1").get().entry
        XCTAssertEqual(e.amount, 59); XCTAssertEqual(e.currency, "USD"); XCTAssertEqual(e.accountAmount, d("420.08"))
        XCTAssertEqual(e.occurredAt, "2026-11-21T20:15:00+08:00")

        var real = x; real.actualAccountAmount = d("418.6")                            // the bank's figure (user)
        XCTAssertEqual(Recording.conversionText(real, state: s), "实际计入 ¥418.60 CNY 账户（按账户实际扣款）")
        XCTAssertEqual(try Recording.save(real, state: s, clock: at, id: "e2").get().entry.accountAmount, d("418.6"))

        let sw = Recording.switchCurrency("SGD", x, state: s)                           // 59 USD → SGD
        XCTAssertEqual(sw.draft.amountText, "77.08")
        XCTAssertEqual(sw.toast, "US$59.00 → S$77.08")
        XCTAssertNil(sw.draft.actualAccountAmount)
        XCTAssertEqual(Recording.amount(sw.draft), d("59") * d("7.12") / d("5.45"))     // exact value kept for saving
    }

    // 「加鸡蛋 4 + 燕麦 6（不同区域），总金额原为 0」→ 总金额自动变 10；账单区域 = 冰箱 + 厨柜
    // 「再把总金额改成 1 点再记」→ 弹「还不能完成」，写明至少 10
    func testItemLinesAutofillAndMinimum() throws {
        let s = try wallet()
        var x = Recording.newDraft(state: s, today: "2026-11-21")!
        x = try Recording.addLines([EntryLine(itemId: "i_egg", amount: 4, qty: 10), EntryLine(itemId: "i_oats", amount: 6, qty: 1000)], to: x, state: s).get()
        XCTAssertEqual(x.amountText, "10")
        XCTAssertEqual(Recording.itemsNote(x, state: s), ItemsNote(text: "物品合计 S$10.00", warn: false))
        XCTAssertEqual(Recording.areasText(x.lines, state: s), "冰箱 + 厨柜")
        x = typed(x, "C", "1")
        XCTAssertEqual(Recording.itemsNote(x, state: s), ItemsNote(text: "物品合计 S$10.00 · 总金额不能少于它", warn: true))
        XCTAssertEqual(Recording.save(x, state: s, clock: at, id: "e1").failure,
                       RecordError(title: "还不能完成", message: "总金额 S$1.00 少于物品金额合计 S$10.00。请把总金额改成至少 S$10.00，或者修改物品的金额。"))
        x = typed(x, "C", "1", "5")
        XCTAssertEqual(Recording.itemsNote(x, state: s), ItemsNote(text: "物品合计 S$10.00 · 其余 S$5.00 不算物品", warn: false))
        let saved = try Recording.save(x, state: s, clock: at, id: "e1").get().entry
        XCTAssertEqual(saved.lines?.count, 2)
        XCTAssertEqual(Recording.areas(of: saved, state: s), [.fridge, .pantry])
        // a larger total stays when lines are added
        var big = typed(Recording.newDraft(state: s, today: "2026-11-21")!, "5", "0")
        big = try Recording.addLines([EntryLine(itemId: "i_egg", amount: 4, qty: 10)], to: big, state: s).get()
        XCTAssertEqual(big.amountText, "50")
    }

    // 跨区域，其中一行没填金额 → 提示每一行都要填金额（同一区域可以不填）
    func testCrossAreaNeedsEveryAmount() throws {
        let s = try wallet()
        var x = typed(Recording.newDraft(state: s, today: "2026-11-21")!, "2", "0")
        x = try Recording.addLines([EntryLine(itemId: "i_egg", amount: 4, qty: 10), EntryLine(itemId: "i_oats", qty: 1000)], to: x, state: s).get()
        XCTAssertEqual(Recording.save(x, state: s, clock: at, id: "e1").failure, RecordError(message: "跨区域的账单，每一行物品都要填金额"))
        var same = typed(Recording.newDraft(state: s, today: "2026-11-21")!, "2", "0")
        same = try Recording.addLines([EntryLine(itemId: "i_egg", amount: 4, qty: 10), EntryLine(itemId: "i_banana", qty: 1200)], to: same, state: s).get()
        XCTAssertNoThrow(try Recording.save(same, state: s, clock: at, id: "e1").get())
    }

    // 同一产品同一规格填两次 → 拒绝；「个」填 1.5 → 拒绝
    func testLineRules() throws {
        let s = try wallet()
        let x = Recording.newDraft(state: s, today: "2026-11-21")!
        XCTAssertEqual(Recording.addLines([EntryLine(itemId: "i_pb", amount: 5, spec: "Skippy 颗粒 340g", status: .full),
                                           EntryLine(itemId: "i_pb", amount: 5, spec: "Skippy 颗粒 340g", status: .low)], to: x, state: s).failure,
                       RecordError(message: "花生酱：同一个规格填了两次"))
        let one = try Recording.addLines([EntryLine(itemId: "i_pb", amount: 5, spec: "Skippy 颗粒 340g", status: .full)], to: x, state: s).get()
        XCTAssertEqual(Recording.addLines([EntryLine(itemId: "i_pb", amount: 5, spec: "Skippy 颗粒 340g", status: .full)], to: one, state: s).failure,
                       RecordError(message: "花生酱：同一个规格填了两次"))
        XCTAssertEqual(Recording.addLines([EntryLine(itemId: "i_egg", amount: 4, qty: 1.5)], to: x, state: s).failure,
                       RecordError(message: "鸡蛋：个数要是整数"))
        XCTAssertEqual(Recording.addLines([EntryLine(itemId: "i_oats", amount: 4, qty: 0)], to: x, state: s).failure,
                       RecordError(message: "燕麦：请填写重量"))
        XCTAssertEqual(Recording.addLines([EntryLine(itemId: "i_pb", amount: 4, spec: " ")], to: x, state: s).failure,
                       RecordError(message: "花生酱：请填写规格名称"))
        XCTAssertEqual(Recording.addLines([EntryLine(itemId: "i_pb", amount: -1, spec: "x")], to: x, state: s).failure,
                       RecordError(message: "花生酱：金额无效"))
        XCTAssertNoThrow(try Recording.addLines([EntryLine(itemId: "i_pb", spec: "Kraft 510g", status: .full,
                                                           specInfo: SpecInfo(brand: "Kraft", size: 510, sizeUnit: .g))], to: x, state: s).get())
    }

    // 再记：保存；面板不关；分类 / 账户 / 币种 / 日期保留，金额 / 备注 / 物品清空
    // 完成：保存；面板收起；日期回到今天
    func testAgainAndDone() throws {
        let s = try wallet()
        var x = Recording.setCategory("cat_dining", Recording.newDraft(state: s, today: "2026-11-21")!)
        x = Recording.pickAccount("cmb", x, state: s)
        x = Recording.switchCurrency("USD", x, state: s).draft
        x.date = "2026-11-19"; x.note = "午饭"
        x = typed(x, "1", "2")
        x = try Recording.addLines([EntryLine(itemId: "i_egg", amount: 4, qty: 10)], to: x, state: s).get()
        let r = try Recording.save(x, state: s, clock: at, id: "e1").get()
        XCTAssertEqual(r.entry.occurredAt, "2026-11-19T12:00:00+08:00")                // past day: noon (mock)
        XCTAssertEqual(r.entry.note, "午饭")
        XCTAssertEqual(r.toast, "浦发银行 · CNY 支出 ¥85.44")                          // what the account moved (mock)
        let again = Recording.next(after: x, again: true, today: "2026-11-21")
        XCTAssertEqual([again.categoryId, again.accountId, again.currency, again.date], ["cat_dining", "cmb", "USD", "2026-11-19"])
        XCTAssertEqual(again.amountText, "0"); XCTAssertEqual(again.note, ""); XCTAssertTrue(again.lines.isEmpty)
        let done = Recording.next(after: x, again: false, today: "2026-11-21")
        XCTAssertEqual(done.date, "2026-11-21")
        XCTAssertEqual(done.categoryId, "cat_dining")
        XCTAssertEqual(Recording.save(Recording.setNote(String(repeating: "x", count: 70), typed(x, "1")), state: s, clock: at, id: "e3")
                        .map(\.entry.note?.count).success, 60)
    }

    // 买菜本周已花 650 SGD（预算 120）再记 90 → 弹「超预算了」，列出买菜 · 本周等已超项
    func testOverBudget() throws {
        var s = try wallet()
        s.entries = [entry("e0", .expense, "cat_grocery", account: "dbs", "650", "SGD", on: "2026-11-18")]
        var x = typed(Recording.newDraft(state: s, today: "2026-11-21")!, "9", "0")
        let r = try Recording.save(x, state: s, clock: at, id: "e1").get()
        let after = s.applying(r.changes)
        let o = try XCTUnwrap(Recording.overBudget(r.entry, state: after))
        XCTAssertEqual(o.title, "超预算了")
        XCTAssertEqual(o.intro, "这笔 S$90.00 记好了，下面的预算已经超出：")
        // month: 740 is under 650 ÷ 7 × 30 = 2785.71, but over 买菜's 120 ÷ 7 × 30 = 514.29
        XCTAssertEqual(o.rows.map(\.label), ["本周总预算", "买菜 · 本周", "买菜 · 11 月（自动）"])
        XCTAssertEqual(o.rows[0].detail, "S$740 / S$650 · 超 S$90")
        XCTAssertEqual(o.rows[1].detail, "S$740 / S$120 · 超 S$620")
        XCTAssertNil(o.note)

        // 居家（没设预算）记一笔使总预算超支 → 「居家 还没设预算，也算在总预算里」
        s.entries = [entry("e0", .expense, "cat_dining", account: "dbs", "600", "SGD", on: "2026-11-18")]
        x = Recording.setCategory("cat_home", typed(Recording.newDraft(state: s, today: "2026-11-21")!, "1", "0", "0"))
        let r2 = try Recording.save(x, state: s, clock: at, id: "e2").get()
        let o2 = try XCTUnwrap(Recording.overBudget(r2.entry, state: s.applying(r2.changes)))
        XCTAssertEqual(o2.rows.map(\.label), ["本周总预算"])
        XCTAssertEqual(o2.note, "「居家」还没设预算，也算在总预算里。")

        // within budget → nothing
        s.entries = []
        let r3 = try Recording.save(typed(Recording.newDraft(state: s, today: "2026-11-21")!, "9"), state: s, clock: at, id: "e3").get()
        XCTAssertNil(Recording.overBudget(r3.entry, state: s.applying(r3.changes)))
    }

    // 收入 → 不检查预算
    func testIncomeIsNotChecked() throws {
        var s = try wallet()
        s.entries = [entry("e0", .expense, "cat_grocery", account: "dbs", "650", "SGD", on: "2026-11-18")]
        let x = typed(Recording.setDirection(.income, Recording.newDraft(state: s, today: "2026-11-21")!, state: s), "5", "0", "0")
        let r = try Recording.save(x, state: s, clock: at, id: "e1").get()
        XCTAssertEqual(r.entry.direction, .income)
        XCTAssertNil(Recording.overBudget(r.entry, state: s.applying(r.changes)))
        XCTAssertEqual(r.toast, "星展银行 DBS · SGD 收入 S$500.00")
    }

    // 所有日期显示带周几
    func testDateLabels() {
        XCTAssertEqual(Recording.dateLabel("2026-11-21", today: "2026-11-21"), "今天 · 周六")
        XCTAssertEqual(Recording.dateLabel("2026-11-20", today: "2026-11-21"), "昨天 · 周五")
        XCTAssertEqual(Recording.dateLabel("2026-11-19", today: "2026-11-21"), "前天 · 周四")
        XCTAssertEqual(Recording.dateLabel("2026-11-18", today: "2026-11-21"), "11月18日 · 周三")
        XCTAssertEqual(Recording.dateLabel("2025-12-31", today: "2026-11-21"), "2025年12月31日 · 周三")
    }
}

extension Result {
    var failure: Failure? { if case .failure(let e) = self { e } else { nil } }
    var success: Success? { if case .success(let v) = self { v } else { nil } }
}
