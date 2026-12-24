import XCTest
import FinanceModel
import FinanceDomain

private func withWallet() throws -> FinanceState {
    var s = try seeded()
    s.settings.displayCurrency = "SGD"
    s.accounts = [Account(id: "dbs", institution: "星展银行 DBS", accountType: .bank, currency: "SGD",
                          openingBalance: 0, openingDate: "2026-11-01")]
    return s
}

private func card(_ item: String, qty: String = "", amount: String = "", note: String = "", spec: String = "") -> LineCard {
    var c = LineCard(itemId: item)
    c.qty = qty; c.amount = amount; c.note = note; c.spec = spec
    return c
}

/// Guide step 4「物品行」: 选物品（跨区域多选、当场新建）→ 填写物品（按用量 / 按产品、旧规格或新规格、同一产品多个规格）、金额校验.
final class ItemLinesTests: XCTestCase {
    func testPickerAreasAndSelection() throws {
        let s = try seeded()
        XCTAssertEqual(ItemPicker.areas(state: s), [.fridge, .pantry])
        let fridge = ItemPicker.items(in: .fridge, state: s)
        XCTAssertEqual(fridge.count, 9)
        XCTAssertEqual(fridge.last?.name, "牛奶")                                   // 按用量 first, then 按产品
        XCTAssertEqual(ItemPicker.items(in: .pantry, state: s).suffix(3).map(\.kind), [.product, .product, .product])
        XCTAssertEqual(ItemPicker.hint(s.item("i_egg")!), "填个数")
        XCTAssertEqual(ItemPicker.hint(s.item("i_oats")!), "填重量")
        XCTAssertEqual(ItemPicker.hint(s.item("i_pb")!), "填规格和状态")

        var sel = ItemPicker.toggle("i_egg", [])
        sel = ItemPicker.toggle("i_oats", sel)
        sel = ItemPicker.toggle("i_pb", sel)
        XCTAssertEqual(sel, ["i_egg", "i_oats", "i_pb"])                            // across areas
        XCTAssertEqual(ItemPicker.areaLabel(.fridge, selection: sel, state: s), "冰箱 · 1")
        XCTAssertEqual(ItemPicker.areaLabel(.pantry, selection: sel, state: s), "厨柜 · 2")
        sel = ItemPicker.toggle("i_oats", sel)
        XCTAssertEqual(sel, ["i_egg", "i_pb"])
        XCTAssertEqual(ItemPicker.areaLabel(.pantry, selection: [], state: s), "厨柜")
        XCTAssertEqual(ItemPicker.fillText(sel), "填写 2 个物品 ›")
    }

    func testCardsAndAnotherSpec() {
        var cards = LineForm.cards(for: ["i_egg", "i_pb"])
        XCTAssertEqual(cards.map(\.itemId), ["i_egg", "i_pb"])
        XCTAssertEqual(cards[1].status, .full)
        cards = LineForm.addSpec(after: 1, cards)                                    // ＋ 同一产品的另一个规格
        XCTAssertEqual(cards.map(\.itemId), ["i_egg", "i_pb", "i_pb"])
        XCTAssertFalse(LineForm.isAnotherSpec(1, cards))
        XCTAssertTrue(LineForm.isAnotherSpec(2, cards))
        XCTAssertEqual(LineForm.submitText(cards), "加到账单 · 3")
        cards = LineForm.remove(at: 2, cards)
        XCTAssertEqual(cards.count, 2)

        // ‹ 选物品 and back: typed cards stay (with their extra specs), unpicked ones go, new picks are added
        cards[0].qty = "10"
        cards = LineForm.addSpec(after: 1, cards)
        cards[2].spec = "Jif"
        let again = LineForm.cards(for: ["i_pb", "i_oats"], keeping: cards)
        XCTAssertEqual(again.map(\.itemId), ["i_pb", "i_pb", "i_oats"])
        XCTAssertEqual(again[1].spec, "Jif")
        XCTAssertEqual(LineForm.cards(for: ["i_egg"], keeping: cards)[0].qty, "10")
    }

    // 加鸡蛋 4 + 燕麦 6（不同区域），总金额原为 0 → 总金额自动变 10；账单区域 = 冰箱 + 厨柜
    func testCardsBecomeLines() throws {
        let s = try withWallet()
        let draft = Recording.newDraft(state: s, today: "2026-11-21")!
        let y = try LineForm.apply([card("i_egg", qty: "10", amount: "4"), card("i_oats", qty: "1000", amount: "6", note: " FairPrice ")],
                                   to: draft, state: s).get()
        XCTAssertEqual(y.amountText, "10")
        XCTAssertEqual(Recording.areasText(y.lines, state: s), "冰箱 + 厨柜")
        XCTAssertEqual(y.lines[0], EntryLine(itemId: "i_egg", amount: 4, qty: 10))
        XCTAssertEqual(y.lines[1].note, "FairPrice")
        // amount is optional (one area)
        let z = try LineForm.apply([card("i_egg", qty: "6")], to: draft, state: s).get()
        XCTAssertNil(z.lines[0].amount)
        XCTAssertEqual(z.amountText, "0")
        // adding more keeps the earlier lines
        let w = try LineForm.apply([card("i_banana", qty: "500", amount: "2")], to: y, state: s).get()
        XCTAssertEqual(w.lines.count, 3)
        XCTAssertEqual(w.amountText, "12")
    }

    func testFormErrors() throws {
        let s = try withWallet()
        let x = Recording.newDraft(state: s, today: "2026-11-21")!
        func err(_ cards: [LineCard]) -> String? { LineForm.apply(cards, to: x, state: s).failure?.message }
        XCTAssertEqual(err([card("i_egg", qty: "1.5")]), "鸡蛋：个数要是整数")              //「个」填 1.5 → 拒绝
        XCTAssertEqual(err([card("i_egg", qty: "")]), "鸡蛋：个数要是整数")
        XCTAssertEqual(err([card("i_oats", qty: "")]), "燕麦：请填写重量")
        XCTAssertEqual(err([card("i_oats", qty: "abc")]), "燕麦：请填写重量")
        XCTAssertEqual(err([card("i_egg", qty: "10", amount: "x")]), "鸡蛋：金额无效")
        XCTAssertEqual(err([card("i_egg", qty: "10", amount: "-1")]), "鸡蛋：金额无效")
        XCTAssertEqual(err([card("i_pb", spec: " ")]), "花生酱：请填写规格名称")
        var bad = card("i_pb", spec: "Skippy"); bad.size = "0"
        XCTAssertEqual(err([bad]), "花生酱：净含量无效")
        bad.size = "abc"
        XCTAssertEqual(err([bad]), "花生酱：净含量无效")
        XCTAssertEqual(err([card("i_pb", spec: "Skippy"), card("i_pb", spec: " Skippy")]), "花生酱：同一个规格填了两次")  // 同一产品同一规格两次
        XCTAssertNil(err([card("i_pb", spec: "Skippy"), card("i_pb", spec: "Jif")]))      // 同一产品多个规格
        // checked card by card: the duplicate is reported before a later card's empty weight
        XCTAssertEqual(err([card("i_pb", spec: "Skippy"), card("i_pb", spec: "Skippy"), card("i_oats")]), "花生酱：同一个规格填了两次")
    }

    func testNewSpecAndKnownSpecs() throws {
        var s = try withWallet()
        let x = Recording.newDraft(state: s, today: "2026-11-21")!
        var c = card("i_pb", amount: "4.95", spec: "Skippy 颗粒 340g")
        c.brand = " Skippy "; c.size = "340"; c.sizeUnit = .g; c.specNote = "颗粒款"; c.status = .low
        let line = try LineForm.apply([c], to: x, state: s).get().lines[0]
        XCTAssertEqual(line.spec, "Skippy 颗粒 340g")
        XCTAssertEqual(line.status, .low)
        XCTAssertEqual(line.specInfo, SpecInfo(brand: "Skippy", size: 340, sizeUnit: .g, note: "颗粒款"))
        XCTAssertNil(try LineForm.apply([card("i_pb", spec: "Kraft")], to: x, state: s).get().lines[0].specInfo)  // nothing extra → none

        // 以前用过的规格 = 规格表 + 以前账单里的规格，按名称去重，最近用过的在前
        s.specs = [StockSpec(id: "sp1", itemId: "i_pb", spec: "Jif 454g", brand: "Jif", size: 454, sizeUnit: .g, status: .full),
                   StockSpec(id: "sp2", itemId: "i_milk", spec: "Meiji 2L", status: .full)]
        s.entries = [entry("e1", .expense, "cat_grocery", account: "dbs", "5", "SGD", on: "2026-11-10", lines: [line]),
                     entry("e2", .expense, "cat_grocery", account: "dbs", "3", "SGD", on: "2026-11-18",
                           lines: [EntryLine(itemId: "i_pb", spec: "Kraft", status: .full)]),
                     entry("e3", .expense, "cat_grocery", account: "dbs", "6", "SGD", on: "2026-11-05",
                           lines: [EntryLine(itemId: "i_pb", spec: "Jif 454g", status: .full)])]
        let known = LineForm.knownSpecs("i_pb", state: s)
        XCTAssertEqual(known.map(\.spec), ["Kraft", "Skippy 颗粒 340g", "Jif 454g"])
        XCTAssertEqual(LineForm.specLine(known[1].info), "Skippy · 340 g · 颗粒款")
        XCTAssertEqual(LineForm.specLine(known[2].info), "Jif · 454 g")
        XCTAssertNil(LineForm.specLine(known[0].info))

        // picking a spec from an earlier bill carries its brand / size (settlement creates the spec from it);
        // a spec already in 规格表 needs nothing extra; typing the same name = picking it
        var pick = LineForm.pickSpec("Skippy 颗粒 340g", card("i_pb"))
        XCTAssertTrue(LineForm.isKnown(pick, state: s))
        XCTAssertEqual(try LineForm.apply([pick], to: x, state: s).get().lines[0].specInfo, line.specInfo)
        pick = LineForm.pickSpec("Jif 454g", card("i_pb"))
        XCTAssertNil(try LineForm.apply([pick], to: x, state: s).get().lines[0].specInfo)
        XCTAssertTrue(LineForm.isKnown(card("i_pb", spec: " Kraft "), state: s))
        XCTAssertFalse(LineForm.isKnown(card("i_pb", spec: "New"), state: s))
    }

    // 「＋ 新物品」当场新建
    func testNewItemOnTheSpot() throws {
        let s = try seeded()
        let eggIngredient = try XCTUnwrap(s.links.first { $0.itemId == "i_egg" }?.ingredientId)
        func add(_ d: ItemDraft) -> Result<FinanceChanges, FinanceError> { ItemRules.add(d, state: s, newId: "i_new") }

        var d = ItemDraft(area: .fridge)
        d.name = " 酸奶 "; d.kind = .product
        let c = try add(d).get()
        XCTAssertEqual(c.items, [StockItem(id: "i_new", area: .fridge, name: "酸奶", kind: .product, showRestock: true)])
        XCTAssertTrue(c.linksForItems.isEmpty)

        d.name = ""; XCTAssertEqual(add(d).failure?.message, "请填写名称")
        d.name = "鸡蛋"; XCTAssertEqual(add(d).failure?.message, "已有「鸡蛋」")              // same area
        d.area = .pantry; XCTAssertNotNil(try? add(d).get())                             // another area is fine

        var q = ItemDraft(area: .pantry)
        q.name = "面粉"; q.kind = .qty; q.unit = .g; q.deductBy = .meal
        XCTAssertEqual(add(q).failure?.message, "餐食扣需要先链接 Health 食材")
        q.ingredientId = eggIngredient
        XCTAssertEqual(add(q).failure?.message, "这个食材已链接到别的按用量物品")
        q.deductBy = .manual; q.ingredientId = nil; q.lowAt = "-1"
        XCTAssertEqual(add(q).failure?.message, "请输入有效数量")
        q.lowAt = "300"; q.current = "x"
        XCTAssertEqual(add(q).failure?.message, "请输入有效数量")
        q.current = "500"; q.showRestock = false
        let qc = try add(q).get()
        XCTAssertEqual(qc.items, [StockItem(id: "i_new", area: .pantry, name: "面粉", kind: .qty, unit: .g, deductBy: .manual,
                                            current: 500, lowAt: 300, showRestock: false)])
        q.lowAt = ""; q.current = ""
        XCTAssertNil(try add(q).get().items[0].lowAt)                                    // 不设补货线
        XCTAssertEqual(try add(q).get().items[0].current, 0)

        var p = ItemDraft(area: .fridge)                                                // a product may share the ingredient
        p.name = "鸡蛋礼盒"; p.kind = .product; p.ingredientId = eggIngredient
        XCTAssertEqual(try add(p).get().linksForItems["i_new"], .some(StockIngredientLink(itemId: "i_new", ingredientId: eggIngredient)))

        let choices = ItemRules.ingredientChoices([(eggIngredient, "鸡蛋"), ("ing_apple", "苹果")], itemId: nil, state: s)
        XCTAssertEqual(choices.map(\.takenByQty), [true, false])
        XCTAssertEqual(choices[0].label, "鸡蛋（已链接到别的按用量物品）")
        XCTAssertEqual(ItemRules.ingredientChoices([(eggIngredient, "鸡蛋")], itemId: "i_egg", state: s)[0].takenByQty, false)
    }
}
