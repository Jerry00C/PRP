import XCTest
import FinanceModel
import FinanceDomain
import HealthModel

private func meal(_ date: String, _ s: MealSession, _ items: [(String, Double?)], logged: Bool = true) -> Meal {
    let p = items.map { PortionItem(ingredientId: $0.0, qty: $0.1) }
    return Meal(date: date, mealSession: s, status: logged ? .logged : .planned, items: p,
                logged: logged ? LoggedMeal(items: p, macro: Macro(kcal: 0, protein: 0, carb: 0, fat: 0), loggedAt: "\(date)T12:00:00+08:00") : nil)
}

private func batch(_ id: String, _ t: FrozenPrepType, _ date: String, raw: Double, cooked: Double) -> FrozenPrep {
    FrozenPrep(id: id, type: t, date: date, rawG: raw, cookedG: cooked, ratio: cooked / raw, remainingG: cooked)
}

private func bill(_ id: String, on date: String, note: String? = nil, _ lines: [EntryLine]) -> Entry {
    let iso = "\(date)T12:00:00+08:00"
    return Entry(id: id, direction: .expense, categoryId: "cat_grocery", accountId: "dbs", amount: 100, currency: "SGD",
                 accountAmount: 100, occurredAt: iso, createdAt: iso, updatedAt: iso, note: note, lines: lines)
}

/// Seeded on 11/21 (Saturday), a DBS SGD account, last settled 11/13.
private func stock() throws -> FinanceState {
    var s = try seeded()
    s.accounts = [Account(id: "dbs", institution: "星展银行 DBS", accountType: .bank, currency: "SGD", openingBalance: 0, openingDate: "2026-11-01")]
    s.lastCutoff = "2026-11-13"
    return s
}

private func rows(_ s: FinanceState, _ meals: [Meal] = [], _ batches: [FrozenPrep] = [], to cutoff: String = "2026-11-20") -> [SettleRow] {
    Settle.rows(state: s, health: SettleInput(meals: meals, batches: batches), from: Settle.window(state: s, today: "2026-11-21")!.from, cutoff: cutoff)
}

private func settle(_ s: FinanceState, _ rows: [SettleRow], cutoff: String = "2026-11-20") -> FinanceState {
    s.applying(Settle.apply(rows, state: s, from: Settle.window(state: s, today: "2026-11-21")!.from, cutoff: cutoff,
                            settledAt: "2026-11-21T09:00:00+08:00", newId: { "id_\($0)" }).changes)
}

/// Guide「规则清单与测试用例 → 家当 / 结算」.
final class SettlementTests: XCTestCase {
    // 今天 11/21，上次截止 11/13 → 截止日可选 11/14–11/20，默认 11/20；11/21 不可选
    func testWindow() throws {
        let s = try stock()
        let w = try XCTUnwrap(Settle.window(state: s, today: "2026-11-21"))
        XCTAssertEqual(w, SettleWindow(from: "2026-11-14", latest: "2026-11-20"))
        XCTAssertTrue(Settle.isValid("2026-11-14", w)); XCTAssertTrue(Settle.isValid("2026-11-20", w))
        XCTAssertFalse(Settle.isValid("2026-11-21", w)); XCTAssertFalse(Settle.isValid("2026-11-13", w))
        let st = Settle.status(state: s, today: "2026-11-21")
        XCTAssertEqual(st.text, "上次结算到 11/13 周五")
        XCTAssertEqual(st.button, "结算 ›"); XCTAssertTrue(st.enabled)
        XCTAssertEqual(Settle.rangeText(from: w.from, cutoff: w.latest), "范围 11/14 周六 – 11/20 周五。今天的记录留到下次。结算后改这段时间的账单或餐食，家当不会跟着变。")
    }

    // 已结算到昨天 → 按钮变「已结算到昨天」，不能再结算
    func testSettledToYesterday() throws {
        var s = try stock()
        s.lastCutoff = "2026-11-20"
        XCTAssertNil(Settle.window(state: s, today: "2026-11-21"))
        let st = Settle.status(state: s, today: "2026-11-21")
        XCTAssertEqual(st.button, "已结算到昨天"); XCTAssertFalse(st.enabled)
    }

    // 还没结算过：从开始使用那天算起；当天「明天可以结算」(user, 2026-11-22)
    func testNeverSettled() throws {
        var s = try seeded()
        XCTAssertNil(s.lastCutoff); XCTAssertEqual(s.startedOn, "2026-11-21")
        let first = Settle.status(state: s, today: "2026-11-21")
        XCTAssertEqual(first.text, "还没有结算 · 从 11/21 周六开始算")
        XCTAssertEqual(first.button, "明天可以结算"); XCTAssertFalse(first.enabled)
        XCTAssertNil(Settle.window(state: s, today: "2026-11-21"))
        XCTAssertEqual(Settle.window(state: s, today: "2026-11-23"), SettleWindow(from: "2026-11-21", latest: "2026-11-22"))
        XCTAssertEqual(Settle.status(state: s, today: "2026-11-23").button, "结算 ›")
        s.startedOn = nil                                                          // no start date: nothing to go on
        XCTAssertNil(Settle.window(state: s, today: "2026-11-23"))
    }

    // 范围内账单行：鸡蛋 10 个 → 入库 +10；花生酱新规格 Kraft 510g（充足）→ 结算后新建该规格；记账时不新建
    func testIncomingFromBills() throws {
        var s = try stock()
        let kraft = EntryLine(itemId: "i_pb", amount: 6, spec: "Kraft 510g", status: .full, specInfo: SpecInfo(brand: "Kraft", size: 510, sizeUnit: .g))
        s.entries = [bill("b1", on: "2026-11-18", note: "FairPrice", [EntryLine(itemId: "i_egg", amount: 4, qty: 10), kraft]),
                     bill("b0", on: "2026-11-13", [EntryLine(itemId: "i_egg", qty: 30)]),          // already settled
                     bill("b2", on: "2026-11-21", [EntryLine(itemId: "i_egg", qty: 6)])]            // today: next time
        XCTAssertTrue(s.specs.isEmpty)
        let r = rows(s)
        XCTAssertEqual(r.map(\.group), [.incoming, .incoming])
        XCTAssertEqual(r[0].itemId, "i_egg"); XCTAssertEqual(r[0].delta, 10)
        XCTAssertEqual(r[0].source, "11/18 周三 FairPrice")
        XCTAssertEqual(r[1].spec, "Kraft 510g"); XCTAssertEqual(r[1].status, .full); XCTAssertNil(r[1].delta)
        XCTAssertEqual(Settle.confirmText(r), "确认结算 · 2 条")

        let after = settle(s, r)
        XCTAssertEqual(after.item("i_egg")?.current, 10)
        let sp = try XCTUnwrap(after.specs.first { $0.itemId == "i_pb" })
        XCTAssertEqual(sp.spec, "Kraft 510g"); XCTAssertEqual(sp.brand, "Kraft"); XCTAssertEqual(sp.size, 510); XCTAssertEqual(sp.sizeUnit, .g)
        XCTAssertEqual(sp.status, .full)
        XCTAssertEqual(after.lastCutoff, "2026-11-20")
        XCTAssertEqual(after.settlements, [Settlement(id: "id_settle", from: "2026-11-14", cutoff: "2026-11-20", settledAt: "2026-11-21T09:00:00+08:00", rowCount: 2)])
        XCTAssertEqual(after.logs.map(\.date), ["2026-11-20", "2026-11-20"])                    // log date = 截止日
        XCTAssertEqual(after.logs.map(\.source), [.settle, .settle])
        XCTAssertEqual(after.logs[0].delta, 10); XCTAssertEqual(after.logs[0].note, "11/18 周三 FairPrice")
        XCTAssertEqual(after.logs[1].status, .full); XCTAssertEqual(after.logs[1].spec, "Kraft 510g")
        // an existing spec only changes status
        var again = after
        again.lastCutoff = "2026-11-17"
        let low = EntryLine(itemId: "i_pb", spec: "Kraft 510g", status: .low)
        again.entries = [bill("b3", on: "2026-11-19", [low])]
        let twice = settle(again, rows(again))
        XCTAssertEqual(twice.specs.filter { $0.itemId == "i_pb" }.count, 1)
        XCTAssertEqual(twice.specs.first { $0.itemId == "i_pb" }?.status, .low)
    }

    // 鸡批次生熟比 0.75 和 0.7375，餐里鸡肉 300 g（生重）→ 备餐鸡 −223 g（平均 0.74375）
    func testMealUsesAverageRatio() throws {
        let s = try stock()
        let batches = [batch("p1", .chickenMince, "2026-11-01", raw: 2000, cooked: 1500), batch("p2", .chickenMince, "2026-11-08", raw: 2000, cooked: 1475)]
        XCTAssertEqual(Settle.prepRatio(.chicken, state: s, batches: batches), 0.74375, accuracy: 1e-9)
        XCTAssertEqual(Settle.prepRatio(.rice, state: s, batches: batches), 2.5)                 // no batch → default
        let r = rows(s, [meal("2026-11-18", .lunch, [("chicken", 300)])], batches)
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r[0].group, .meal); XCTAssertEqual(r[0].itemId, "i_prep_chicken"); XCTAssertEqual(r[0].delta, -223)
        XCTAssertEqual(r[0].source, "11/14 周六–11/20 周五 的餐")
    }

    // 范围内做了一批鸡：生 2000 → 熟 1500 → 备餐鸡 +1500；鸡胸肉碎（生）−2000
    func testBatchInRange() throws {
        let s = try stock()
        let r = rows(s, [], [batch("p3", .chickenMince, "2026-11-15", raw: 2000, cooked: 1500), batch("p0", .rice, "2026-11-10", raw: 500, cooked: 1250)])
        XCTAssertEqual(r.map(\.group), [.prep, .prep])
        XCTAssertEqual(r.map(\.itemId), ["i_prep_chicken", "i_chicken_raw"])
        XCTAssertEqual(r.map(\.delta), [1500, -2000])
        XCTAssertEqual(r.map(\.source), ["11/15 周日 做了一批 · 熟重", "11/15 周日 做备餐用掉 · 生重"])
    }

    // 餐里用了花生酱（按产品、已链接）→ 状态确认里每个规格一行，默认当前状态；适量（qty 空）不扣；只有 Log 了的餐
    func testAskAndSkips() throws {
        var s = try stock()
        s.specs = [StockSpec(id: "sp1", itemId: "i_pb", spec: "Skippy 颗粒 340g", status: .low),
                   StockSpec(id: "sp2", itemId: "i_pb", spec: "Jif 454g", status: .full)]
        let meals = [meal("2026-11-16", .breakfast, [("pb", 15), ("egg", 2), ("oats", nil)]),
                     meal("2026-11-17", .breakfast, [("pb", nil), ("egg", 1)]),
                     meal("2026-11-18", .breakfast, [("egg", 3)], logged: false),                     // planned only
                     meal("2026-11-12", .breakfast, [("egg", 5)])]                                    // before the range
        let r = rows(s, meals)
        XCTAssertEqual(r.filter { $0.group == .meal }.map(\.itemId), ["i_egg"])                       // oats 适量 → no row
        XCTAssertEqual(r.first { $0.group == .meal }?.delta, -3)
        let ask = r.filter { $0.group == .ask }
        XCTAssertEqual(ask.map(\.spec), ["Jif 454g", "Skippy 颗粒 340g"])
        XCTAssertEqual(ask.map(\.status), [.full, .low])
        XCTAssertEqual(ask[0].source, "餐里用到 1 次")                                     // 适量 does not count (mock)
        var edited = r
        let i = edited.firstIndex { $0.spec == "Skippy 颗粒 340g" }!
        edited[i].status = .out
        let after = settle(s, edited)
        XCTAssertEqual(after.specs.first { $0.id == "sp1" }?.status, .out)
        XCTAssertEqual(after.item("i_egg")?.current, 0)                                              // 扣到负数 → 停在 0
    }

    // 取消勾选某行后确认 → 该行不生效；扣到负数停在 0；可以改数量
    func testUncheckEditAndFloor() throws {
        var s = try stock()
        s.items[s.items.firstIndex { $0.id == "i_oats" }!].current = 100
        s.entries = [bill("b1", on: "2026-11-15", [EntryLine(itemId: "i_egg", qty: 10), EntryLine(itemId: "i_banana", qty: 500)])]
        var r = rows(s, [meal("2026-11-16", .breakfast, [("oats", 250)])])
        XCTAssertEqual(r.map(\.itemId), ["i_egg", "i_banana", "i_oats"])
        r[1].on = false
        r[0].delta = 12
        XCTAssertEqual(Settle.confirmText(r), "确认结算 · 2 条")
        let after = settle(s, r)
        XCTAssertEqual(after.item("i_egg")?.current, 12)
        XCTAssertEqual(after.item("i_banana")?.current, 0)
        XCTAssertEqual(after.item("i_oats")?.current, 0)                                             // 100 − 250 → 0
        XCTAssertEqual(after.settlements.last?.rowCount, 2)
        XCTAssertFalse(after.logs.contains { $0.itemId == "i_banana" })
    }

    // 没有任何可导入的记录也可以确认，只是把截止日往前推；改截止日就重新生成
    func testEmptySettlementAndCutoff() throws {
        var s = try stock()
        s.entries = [bill("b1", on: "2026-11-19", [EntryLine(itemId: "i_egg", qty: 10)])]
        XCTAssertEqual(rows(s, to: "2026-11-18"), [])
        XCTAssertEqual(Settle.confirmText([]), "确认结算 · 0 条")
        let after = settle(s, [], cutoff: "2026-11-18")
        XCTAssertEqual(after.lastCutoff, "2026-11-18")
        XCTAssertEqual(after.settlements.last?.rowCount, 0)
        XCTAssertEqual(Settle.apply([], state: s, from: "2026-11-14", cutoff: "2026-11-18", settledAt: "x", newId: { $0 }).toast,
                       "已结算到 11/18 周三 · 0 条")
        XCTAssertEqual(rows(after, to: "2026-11-20").map(\.delta), [10])                             // the bill on 11/19 comes next time
    }

    // 结算后改这段时间的账单：提示，不重算
    func testSettledDayNote() throws {
        let s = try stock()
        XCTAssertEqual(Settle.settledNote("2026-11-13", state: s), "这天家当已结算，库存不会跟着变，需要的话去家当里手动调整")
        XCTAssertNil(Settle.settledNote("2026-11-14", state: s))
        XCTAssertNil(Settle.settledNote("2026-11-10", state: try seeded()))
    }

    // 验收：导入 Health 的 Week 1 计划、Log 几天餐后，结算能算出鸡蛋、燕麦、备餐的消耗
    func testWeekOnePlan() throws {
        struct Plan: Decodable { var meals: [Meal] }
        let plan = try JSONDecoder().decode(Plan.self, from: Data(contentsOf: docs.appendingPathComponent("PRP_plan_week1.json")))
        let meals = plan.meals.map { m -> Meal in
            guard m.date <= "2026-11-25" else { return m }                                           // Log 11/23–11/25
            var x = m; x.status = .logged
            x.logged = LoggedMeal(items: m.items, macro: Macro(kcal: 0, protein: 0, carb: 0, fat: 0), loggedAt: "\(m.date)T20:00:00+08:00")
            return x
        }
        var s = try seeded()
        s.lastCutoff = "2026-11-22"
        s.specs = [StockSpec(id: "sp1", itemId: "i_pb", spec: "Skippy", status: .full), StockSpec(id: "sp2", itemId: "i_whey", spec: "ON 2lb", status: .full)]
        let w = try XCTUnwrap(Settle.window(state: s, today: "2026-11-27"))
        XCTAssertEqual(w, SettleWindow(from: "2026-11-23", latest: "2026-11-26"))
        let r = Settle.rows(state: s, health: SettleInput(meals: meals, batches: []), from: w.from, cutoff: w.latest)
        let use = Dictionary(uniqueKeysWithValues: r.filter { $0.group == .meal }.map { ($0.itemId, $0.delta!) })
        XCTAssertEqual(use, ["i_egg": -6, "i_oats": -210, "i_banana": -360,
                             "i_prep_chicken": -563, "i_prep_rice": -2050, "i_prep_beef": -525])           // × 0.75 / 2.5 / 0.7
        XCTAssertEqual(r.filter { $0.group == .ask }.map(\.source), ["餐里用到 3 次", "餐里用到 9 次"])
        let after = s.applying(Settle.apply(r, state: s, from: w.from, cutoff: w.latest, settledAt: "t", newId: { $0 }).changes)
        XCTAssertEqual(after.lastCutoff, "2026-11-26")
        XCTAssertEqual(after.item("i_egg")?.current, 0)
    }
}

/// Spec 家当: 首页、区域页、物品详情、手动调整、规格、物品设置.
final class StockPagesTests: XCTestCase {
    func testHomeAndArea() throws {
        var s = try stock()
        XCTAssertEqual(StockPages.areaTile(.fridge, state: s), AreaTile(count: 9, restock: 9))       // all at 0 / no specs
        XCTAssertEqual(StockPages.areaTile(.closet, state: s), AreaTile(count: 0, restock: 0))       // no more Soon (mock v6)
        s.items[s.items.firstIndex { $0.id == "i_egg" }!].current = 12
        XCTAssertEqual(StockPages.areaTile(.fridge, state: s)?.restock, 8)
        XCTAssertEqual(StockPages.counts(.pantry, state: s), [.qty: 3, .product: 3])
        XCTAssertEqual(StockPages.areaNote(state: s), "上次结算到 11/13 周五 · 数量是结算后的大概值")

        let egg = try XCTUnwrap(StockPages.tiles(.fridge, kind: .qty, state: s).first { $0.itemId == "i_egg" })
        XCTAssertEqual(egg.meta, "餐食扣 · 🔗 已链接")
        XCTAssertEqual(egg.value, "12"); XCTAssertEqual(egg.unit, "个")
        XCTAssertFalse(egg.restock)
        XCTAssertEqual(egg.fill, 1)                                                                   // max(12, 4 × 3) = 12
        XCTAssertEqual(egg.lowMark!, 4.0 / 12, accuracy: 1e-9)
        XCTAssertEqual(egg.foot, "补货线 4 个")
        s.items[s.items.firstIndex { $0.id == "i_veg" }!].current = 1500
        let veg = try XCTUnwrap(StockPages.tiles(.fridge, kind: .qty, state: s).first { $0.itemId == "i_veg" })
        XCTAssertEqual(veg.meta, "手动扣"); XCTAssertEqual(veg.value, "1.5"); XCTAssertEqual(veg.unit, "kg")
        s.specs = [StockSpec(id: "a", itemId: "i_milk", spec: "Meiji 2L", status: .low), StockSpec(id: "b", itemId: "i_milk", spec: "HL 1L", status: .low)]
        let milk = try XCTUnwrap(StockPages.tiles(.fridge, kind: .product, state: s).first)
        XCTAssertEqual(milk.meta, "按产品")
        XCTAssertEqual(milk.statusCounts.map(\.0), [.low]); XCTAssertEqual(milk.statusCounts.map(\.1), [2])
        XCTAssertEqual(milk.foot, "2 个规格")
        XCTAssertTrue(milk.restock)
        XCTAssertEqual(Restock.list(area: .fridge, state: s).first { $0.item.id == "i_milk" }?.note, "快没了")
    }

    // 买过的价格：鸡蛋 10 个 4.20 → 0.42 / 个；燕麦 1000 g 5.60 → 2.80 / 斤；Skippy 340 g 4.95 → 1.46 / 100 g
    func testPurchasesAndTags() throws {
        var s = try stock()
        s.entries = [bill("b1", on: "2026-11-18", note: "FairPrice", [EntryLine(itemId: "i_egg", amount: d("4.20"), qty: 10),
                                                                      EntryLine(itemId: "i_oats", amount: d("5.60"), note: "Sheng Siong", qty: 1000)]),
                     bill("b2", on: "2026-11-19", [EntryLine(itemId: "i_egg", qty: 6),
                                                   EntryLine(itemId: "i_pb", amount: d("4.95"), spec: "Skippy 340g", status: .full)])]
        s.specs = [StockSpec(id: "sp", itemId: "i_pb", spec: "Skippy 340g", brand: "Skippy", size: 340, sizeUnit: .g, status: .full)]
        let egg = ItemPages.purchases("i_egg", state: s)
        XCTAssertEqual(egg.map(\.title), ["11/19 周四", "11/18 周三 · FairPrice"])                    // newest first
        XCTAssertEqual(egg.map(\.detail), ["6 个 · 没填金额", "10 个 · S$4.20"])
        XCTAssertEqual(egg.map(\.price), ["—", "S$0.42/个"])
        XCTAssertEqual(ItemPages.purchases("i_oats", state: s).first?.title, "11/18 周三 · Sheng Siong")    // 来源 first
        XCTAssertEqual(ItemPages.purchases("i_oats", state: s).first?.price, "S$2.80/斤")
        let cards = ItemPages.specCards("i_pb", state: s)
        XCTAssertEqual(cards.map(\.spec), ["Skippy 340g"])
        XCTAssertEqual(cards[0].line, "Skippy · 340 g")
        XCTAssertEqual(cards[0].countText, "1 次")
        XCTAssertEqual(cards[0].buys.first?.price, "S$1.46/100 g")
        s.specs[0].size = nil
        XCTAssertEqual(ItemPages.specCards("i_pb", state: s)[0].buys.first?.price, "")             // 没填净含量不显示

        let tags = ItemPages.tags("i_prep_chicken", state: s, ingredientName: { $0 == "chicken" ? "鸡胸肉碎（生）" : nil },
                                  batches: [batch("p", .chickenMince, "2026-11-01", raw: 2000, cooked: 1480)])
        XCTAssertEqual(tags, ["冰箱", "按用量 · 餐食扣", "🔗 鸡胸肉碎（生）", "生熟比 ×0.74（平均）"])
        XCTAssertEqual(ItemPages.tags("i_soy", state: s, ingredientName: { _ in nil }, batches: []), ["厨柜", "按产品"])
        XCTAssertEqual(ItemPages.qtyNote(s.item("i_egg")!), "低于 4 个 提醒补货")
    }

    // − 手动扣（可全部用完）/ ＋ 手动加，记 log
    func testManualAdjust() throws {
        var s = try stock()
        s.items[s.items.firstIndex { $0.id == "i_oats" }!].current = 200
        let minus = try StockEdits.adjust("i_oats", add: false, amount: "300", note: "过期扔了", state: s, today: "2026-11-21", id: "l1").get()
        let a = s.applying(minus)
        XCTAssertEqual(a.item("i_oats")?.current, 0)                                                 // 停在 0
        XCTAssertEqual(a.logs.last, StockLog(id: "l1", date: "2026-11-21", itemId: "i_oats", delta: -300, source: .manual, note: "过期扔了"))
        let plus = try StockEdits.adjust("i_oats", add: true, amount: "500", note: "", state: a, today: "2026-11-21", id: "l2").get()
        XCTAssertEqual(a.applying(plus).item("i_oats")?.current, 500)
        XCTAssertEqual(a.applying(plus).logs.last?.note, "手动")
        let all = try StockEdits.useAll("i_oats", state: a.applying(plus), today: "2026-11-21", id: "l3").get()
        XCTAssertEqual(a.applying(plus).applying(all).item("i_oats")?.current, 0)
        XCTAssertEqual(all.logs.first?.delta, -500); XCTAssertEqual(all.logs.first?.note, "全部用完")
        XCTAssertEqual(StockEdits.adjust("i_oats", add: true, amount: "0", note: "", state: s, today: "2026-11-21", id: "x").failureText, "请输入数量")
        XCTAssertEqual(StockEdits.adjust("i_egg", add: true, amount: "1.5", note: "", state: s, today: "2026-11-21", id: "x").failureText, "个数要是整数")
        XCTAssertEqual(StockEdits.useAll("i_oats", state: s.applying(minus), today: "2026-11-21", id: "x").failureText, "已经是 0 了")

        let recent = ItemPages.recentLogs("i_oats", state: a.applying(plus))
        XCTAssertEqual(recent.map(\.label), ["11/21 周六 · 手动", "11/21 周六 · 过期扔了"])
        XCTAssertEqual(recent.map(\.value), ["+500 g", "-300 g"])
    }

    // 规格：状态三按钮（点了即改，记 log）；「＋ 规格」名称必填、同名拒绝
    func testSpecs() throws {
        var s = try stock()
        let add = try StockEdits.addSpec("i_pb", name: " Skippy 颗粒 340g ", brand: "Skippy", size: "340", unit: .g, note: "", state: s, id: "sp1").get()
        s.apply(add)
        XCTAssertEqual(s.specs, [StockSpec(id: "sp1", itemId: "i_pb", spec: "Skippy 颗粒 340g", brand: "Skippy", size: 340, sizeUnit: .g, status: .full)])
        XCTAssertEqual(StockEdits.addSpec("i_pb", name: "Skippy 颗粒 340g", brand: "", size: "", unit: .g, note: "", state: s, id: "x").failureText, "已有这个规格")
        XCTAssertEqual(StockEdits.addSpec("i_pb", name: "  ", brand: "", size: "", unit: .g, note: "", state: s, id: "x").failureText, "请填写规格名称")
        XCTAssertEqual(StockEdits.addSpec("i_pb", name: "Jif", brand: "", size: "-1", unit: .g, note: "", state: s, id: "x").failureText, "净含量无效")
        s.apply(StockEdits.setStatus("sp1", .out, state: s, today: "2026-11-21", id: "l1"))
        XCTAssertEqual(s.specs[0].status, .out)
        XCTAssertEqual(s.logs.last, StockLog(id: "l1", date: "2026-11-21", itemId: "i_pb", spec: "Skippy 颗粒 340g", status: .out, source: .manual, note: "Skippy 颗粒 340g"))
        XCTAssertEqual(ItemPages.recentLogs("i_pb", state: s).first?.value, "没了")
    }

    // 物品设置：链接已被别的按用量物品链接的食材 → 保存时拒绝；「餐食扣」但没链接 → 拒绝；删除有账单用到时再点一次确认
    func testItemSettings() throws {
        var s = try stock()
        var d = ItemRules.draft(for: s.item("i_veg")!, state: s)
        XCTAssertEqual(d.name, "蔬菜"); XCTAssertEqual(d.lowAt, "300"); XCTAssertNil(d.ingredientId)
        d.ingredientId = "egg"
        XCTAssertEqual(ItemRules.update("i_veg", d, state: s).failureText, "这个食材已链接到别的按用量物品")
        d.ingredientId = nil; d.deductBy = .meal
        XCTAssertEqual(ItemRules.update("i_veg", d, state: s).failureText, "餐食扣需要先链接 Health 食材")
        d.deductBy = .manual; d.name = "鸡蛋"
        XCTAssertEqual(ItemRules.update("i_veg", d, state: s).failureText, "已有「鸡蛋」")
        d.name = "青菜"; d.ingredientId = "veg"; d.deductBy = .meal; d.lowAt = ""; d.showRestock = false; d.area = .pantry
        s.apply(try ItemRules.update("i_veg", d, state: s).get())
        XCTAssertEqual(s.item("i_veg")?.name, "青菜"); XCTAssertNil(s.item("i_veg")?.lowAt); XCTAssertEqual(s.item("i_veg")?.area, .pantry)
        XCTAssertEqual(s.item("i_veg")?.current, 0)                                                   // 现在大约有 only when adding
        XCTAssertEqual(s.links.first { $0.itemId == "i_veg" }?.ingredientId, "veg")
        // the egg's own link is not 「别的」
        XCTAssertNoThrow(try ItemRules.update("i_egg", ItemRules.draft(for: s.item("i_egg")!, state: s), state: s).get())

        s.entries = [bill("b1", on: "2026-11-18", [EntryLine(itemId: "i_egg", qty: 10)])]
        XCTAssertEqual(ItemRules.delete("i_egg", confirmed: false, state: s), .confirm("有账单用到它，再点删除"))
        guard case .done(let c) = ItemRules.delete("i_egg", confirmed: true, state: s) else { return XCTFail() }
        let gone = s.applying(c)
        XCTAssertNil(gone.item("i_egg")); XCTAssertFalse(gone.links.contains { $0.itemId == "i_egg" })
        guard case .done = ItemRules.delete("i_veg", confirmed: false, state: s) else { return XCTFail() }    // no bill: at once
    }
}
