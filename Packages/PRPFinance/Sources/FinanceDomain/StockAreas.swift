import Foundation
import FinanceModel

/// 「新区域 / 编辑区域」 as typed.
public struct AreaDraft: Equatable, Sendable {
    public var id: AreaId?
    public var name: String
    public var icon: String
    public init(id: AreaId? = nil, name: String, icon: String) { self.id = id; self.name = name; self.icon = icon }
}

/// 家当 areas (docs/mocks/PRP_UI_Mock_v6_Stock_Areas.html, 2026-11-29): the 6 built-in ones can be renamed, get another
/// icon and be hidden; own ones can also be deleted when empty. Hidden areas leave 家当, Home and 记一笔.
public enum StockAreas {
    public static let maxAreas = 12
    public static let maxName = 6
    /// The icons to pick (SF Symbols) and what they are.
    public static let icons: [(symbol: String, name: String)] = [
        ("refrigerator", "冰箱"), ("cabinet", "柜子"), ("tshirt", "衣服"), ("desktopcomputer", "电脑"), ("shower", "淋浴"),
        ("shippingbox", "箱子"), ("leaf", "植物"), ("car", "车"), ("books.vertical", "书"), ("wrench.and.screwdriver", "工具"),
        ("bed.double", "床"), ("sofa", "沙发"), ("washer", "洗衣"), ("pawprint", "宠物"), ("pills", "药"), ("gift", "礼物"),
        ("bag", "包"), ("cup.and.saucer", "杯子"),
    ]

    public static func visible(_ s: FinanceState) -> [StockArea] { s.stockAreas.filter { !$0.hidden } }

    static func items(_ id: AreaId, _ s: FinanceState) -> Int { s.items.filter { $0.area == id }.count }

    /// Name 1–6 characters, not another area's; one of the icons; at most 12 areas.
    public static func save(_ d: AreaDraft, state: FinanceState, newId: () -> String) -> Result<FinanceChanges, FinanceError> {
        let old = d.id.flatMap { state.stockArea($0) }
        if d.id != nil && old == nil { return .failure(FinanceError("找不到这个区域")) }
        if old == nil && state.stockAreas.count >= maxAreas { return .failure(FinanceError("最多 12 个区域")) }
        let name = d.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...maxName).contains(name.count) else { return .failure(FinanceError("名字 1–6 个字")) }
        if state.stockAreas.contains(where: { $0.id != d.id && $0.name == name }) { return .failure(FinanceError("已经有「\(name)」了")) }
        guard icons.contains(where: { $0.symbol == d.icon }) else { return .failure(FinanceError("选一个图标")) }
        var a = old ?? StockArea(id: AreaId(newId()), name: name, icon: d.icon, order: (state.stockAreas.map(\.order).max() ?? -1) + 1)
        a.name = name; a.icon = d.icon
        var c = FinanceChanges(); c.areas = [a]
        return .success(c)
    }

    /// 区域 ⚙ switch. An area with items stays visible; one area at least stays visible.
    public static func setHidden(_ id: AreaId, _ hidden: Bool, state: FinanceState) -> Result<FinanceChanges, FinanceError> {
        guard var a = state.stockArea(id) else { return .failure(FinanceError("找不到这个区域")) }
        if hidden && !a.hidden {
            let n = items(id, state)
            if n > 0 { return .failure(FinanceError("区域里还有 \(n) 个物品，不能隐藏")) }
            if visible(state).count <= 1 { return .failure(FinanceError("至少留一个区域")) }
        }
        a.hidden = hidden
        var c = FinanceChanges(); c.areas = [a]
        return .success(c)
    }

    /// Only own areas, and only when empty.
    public static func delete(_ id: AreaId, state: FinanceState) -> Result<FinanceChanges, FinanceError> {
        guard let a = state.stockArea(id) else { return .failure(FinanceError("找不到这个区域")) }
        if a.builtIn { return .failure(FinanceError("自带的区域不能删，可以隐藏")) }
        let n = items(id, state)
        if n > 0 { return .failure(FinanceError("里面还有 \(n) 个物品，先移走或删除")) }
        var c = FinanceChanges(); c.deleteAreaIds = [id]
        return .success(c)
    }

    /// Drag ≡: the new order of all areas.
    public static func reorder(_ ids: [AreaId], state: FinanceState) -> Result<FinanceChanges, FinanceError> {
        let all = state.stockAreas
        guard ids.count == all.count, Set(ids) == Set(all.map(\.id)) else { return .failure(FinanceError("顺序不对，请重试")) }
        var c = FinanceChanges()
        c.areas = ids.enumerated().map { i, id in var a = state.stockArea(id)!; a.order = i; return a }
        return .success(c)
    }
}
