import XCTest
import FinanceModel
import FinanceDomain

/// docs/mocks/PRP_UI_Mock_v6_Stock_Areas.html (2026-11-29): 家当 can have own areas; the 6 built-in ones are all usable.
final class StockAreaTests: XCTestCase {
    func draft(_ name: String, _ icon: String = "leaf", id: AreaId? = nil) -> AreaDraft { AreaDraft(id: id, name: name, icon: icon) }

    func testBuiltIns() throws {
        let s = try seeded()
        XCTAssertEqual(s.stockAreas.map(\.id), [.fridge, .pantry, .closet, .workstation, .bathroom, .other])
        XCTAssertEqual(s.stockAreas.map(\.name), ["冰箱", "厨柜", "衣柜", "工作台", "浴室", "其他"])
        XCTAssertEqual(s.stockAreas.map(\.icon), ["refrigerator", "cabinet", "tshirt", "desktopcomputer", "shower", "shippingbox"])
        XCTAssertTrue(s.stockAreas.allSatisfy(\.builtIn))
        XCTAssertEqual(s.areaName(.pantry), "厨柜")
        // no more Soon: every area has a tile
        XCTAssertEqual(StockPages.areaTile(.closet, state: s), AreaTile(count: 0, restock: 0))
        XCTAssertEqual(StockAreas.icons.count, 18)
    }

    func testAddEditHide() throws {
        var s = try seeded()
        s.apply(try StockAreas.save(draft(" 阳台 "), state: s, newId: { "area_1" }).get())
        let a = try XCTUnwrap(s.stockArea("area_1"))
        XCTAssertEqual([a.name, a.icon], ["阳台", "leaf"])
        XCTAssertEqual(a.order, 6); XCTAssertFalse(a.builtIn)
        XCTAssertEqual(StockAreas.visible(s).map(\.name).last, "阳台")
        func err(_ d: AreaDraft) -> String? { StockAreas.save(d, state: s, newId: { "x" }).failure?.message }
        XCTAssertEqual(err(draft("")), "名字 1–6 个字")
        XCTAssertEqual(err(draft("一二三四五六七")), "名字 1–6 个字")
        XCTAssertEqual(err(draft("冰箱")), "已经有「冰箱」了")
        XCTAssertEqual(err(draft("车里", "rocket")), "选一个图标")
        // built-in: rename and new icon (kept by id); order stays
        s.apply(try StockAreas.save(draft("小冰箱", "refrigerator", id: .fridge), state: s, newId: { "x" }).get())
        XCTAssertEqual(s.areaName(.fridge), "小冰箱")
        XCTAssertEqual(s.stockAreas.first?.id, .fridge)
        XCTAssertNil(err(draft("小冰箱", id: .fridge)))                                  // its own name is no clash
        // at most 12
        for i in 0..<5 { s.apply(try StockAreas.save(draft("区\(i)"), state: s, newId: { "a\(i)" }).get()) }
        XCTAssertEqual(s.stockAreas.count, 12)
        XCTAssertEqual(err(draft("再一个")), "最多 12 个区域")

        // hide: not while it has items; hidden areas leave the lists
        XCTAssertEqual(StockAreas.setHidden(.fridge, true, state: s).failure?.message, "区域里还有 9 个物品，不能隐藏")
        s.apply(try StockAreas.setHidden(.closet, true, state: s).get())
        XCTAssertFalse(StockAreas.visible(s).contains { $0.id == .closet })
        s.apply(try StockAreas.setHidden(.closet, false, state: s).get())
        XCTAssertTrue(StockAreas.visible(s).contains { $0.id == .closet })
    }

    func testDeleteReorderAndItems() throws {
        var s = try seeded()
        s.apply(try StockAreas.save(draft("阳台"), state: s, newId: { "area_1" }).get())
        // an item can go into an own area; the picker shows only visible areas with items
        var d = ItemDraft(area: "area_1"); d.name = "猫砂"; d.kind = .qty; d.unit = .piece; d.deductBy = .manual; d.current = "2"
        s.apply(try ItemRules.add(d, state: s, newId: "i_sand").get())
        XCTAssertEqual(s.item("i_sand")?.area, "area_1")
        XCTAssertEqual(ItemPicker.areas(state: s), [.fridge, .pantry, "area_1"])
        XCTAssertEqual(ItemPicker.areaLabel("area_1", selection: ["i_sand"], state: s), "阳台 · 1")
        XCTAssertEqual(StockPages.areaTile("area_1", state: s)?.count, 1)
        var unknown = ItemDraft(area: "nowhere"); unknown.name = "x"; unknown.kind = .product
        XCTAssertEqual(ItemRules.add(unknown, state: s, newId: "i_x").failure?.message, "选一个区域")

        XCTAssertEqual(StockAreas.delete(.fridge, state: s).failure?.message, "自带的区域不能删，可以隐藏")
        XCTAssertEqual(StockAreas.delete("area_1", state: s).failure?.message, "里面还有 1 个物品，先移走或删除")
        var move = ItemRules.draft(for: s.item("i_sand")!, state: s); move.area = .other
        s.apply(try ItemRules.update("i_sand", move, state: s).get())
        s.apply(try StockAreas.delete("area_1", state: s).get())
        XCTAssertNil(s.stockArea("area_1"))

        let ids: [AreaId] = [.other, .bathroom, .workstation, .closet, .pantry, .fridge]
        s.apply(try StockAreas.reorder(ids, state: s).get())
        XCTAssertEqual(s.stockAreas.map(\.id), ids)
        XCTAssertEqual(StockAreas.reorder([.other], state: s).failure?.message, "顺序不对，请重试")
        // a bill's area text uses the names
        XCTAssertEqual(Recording.areasText([EntryLine(itemId: "i_sand", qty: 1)], state: s), "其他")
    }
}
