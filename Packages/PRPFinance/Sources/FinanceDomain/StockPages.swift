import Foundation
import FinanceModel
import HealthModel
import HealthDomain

// Spec 家当: 首页 / 区域页 / 物品详情 / 物品设置, and the manual changes (手动扣 / 手动加, 规格状态, ＋ 规格).

extension StockStatus {
    public var title: String { switch self { case .full: "充足"; case .low: "快没了"; case .out: "没了" } }
}

public struct AreaTile: Equatable, Sendable {
    public var count: Int
    public var restock: Int
    public init(count: Int, restock: Int) { self.count = count; self.restock = restock }
}

/// One square of an area page.
public struct ItemTile: Sendable, Identifiable {
    public var id: String { itemId }
    public var itemId: String
    public var name: String
    public var meta: String                    // 「餐食扣 · 🔗 已链接」
    public var restock: Bool                   // orange 「补货」
    // 按用量
    public var value = ""                      // 「950」「1.2」
    public var unit = ""                       // 「g」「kg」「个」
    public var fill = 0.0                      // full bar = max(现有, 补货线 × 3)
    public var lowMark: Double?
    // 按产品
    public var statusCounts: [(StockStatus, Int)] = []
    public var foot = ""                       // 「补货线 400 g」「2 个规格」
}

public enum StockPages {
    /// Item count and 「补货 N」 of an area (every area can be used since mock v6); nil = no such area.
    public static func areaTile(_ a: AreaId, state: FinanceState) -> AreaTile? {
        guard state.stockArea(a) != nil else { return nil }
        return AreaTile(count: state.items.filter { $0.area == a }.count, restock: Restock.list(area: a, state: state).count)
    }

    public static func counts(_ a: AreaId, state: FinanceState) -> [StockKind: Int] {
        let mine = state.items.filter { $0.area == a }
        return [.qty: mine.filter { $0.kind == .qty }.count, .product: mine.filter { $0.kind == .product }.count]
    }

    public static func areaNote(state: FinanceState) -> String {
        (state.lastCutoff.map { "上次结算到 \(Settle.day($0))" } ?? "还没有结算") + " · 数量是结算后的大概值"
    }

    public static func meta(_ it: StockItem, state: FinanceState) -> String {
        let how = it.kind == .product ? "按产品" : (it.deductBy == .meal ? "餐食扣" : "手动扣")
        return state.links.contains { $0.itemId == it.id } ? "\(how) · 🔗 已链接" : how
    }

    /// The squares of one tab, by name.
    public static func tiles(_ a: AreaId, kind: StockKind, state: FinanceState) -> [ItemTile] {
        state.items.filter { $0.area == a && $0.kind == kind }
            .sorted { $0.name.compare($1.name, locale: Locale(identifier: "zh_Hans")) == .orderedAscending }
            .map { it in
                var t = ItemTile(itemId: it.id, name: it.name, meta: meta(it, state: state),
                                 restock: Restock.note(it, specs: state.specs) != nil)
                if it.kind == .qty {
                    let now = it.current ?? 0
                    let parts = Restock.amountText(now, unit: it.unit).split(separator: " ")
                    t.value = String(parts.first ?? ""); t.unit = String(parts.last ?? "")
                    let mx = max(now, (it.lowAt ?? 0) * 3, 1)
                    t.fill = min(1, now / mx)
                    t.lowMark = it.lowAt.map { min(1, $0 / mx) }
                    t.foot = it.lowAt.map { "补货线 \(Restock.amountText($0, unit: it.unit))" } ?? "没设补货线"
                } else {
                    let specs = state.specs.filter { $0.itemId == it.id }
                    t.statusCounts = StockStatus.allCases.compactMap { s in
                        let n = specs.filter { $0.status == s }.count
                        return n > 0 ? (s, n) : nil
                    }
                    t.foot = specs.isEmpty ? "还没有规格" : "\(specs.count) 个规格"
                }
                return t
            }
    }
}

public struct Purchase: Equatable, Sendable {
    public var title: String                   // 「11/18 周三 · FairPrice」
    public var detail: String                  // 「10 个 · S$4.20」 / 「S$4.95」
    public var price: String                   // unit price
}

public struct SpecCard: Equatable, Sendable, Identifiable {
    public var id: String
    public var spec: String
    public var line: String?                   // 「Skippy · 340 g · 颗粒款」
    public var countText: String               // 「2 次」
    public var status: StockStatus
    public var buys: [Purchase]
}

public enum ItemPages {
    static func buys(_ itemId: String, state: FinanceState) -> [(Entry, EntryLine)] {
        Bills.sorted(state.entries).flatMap { e in (e.lines ?? []).filter { $0.itemId == itemId }.map { (e, $0) } }
    }

    static func title(_ e: Entry, _ l: EntryLine) -> String {
        let src = [l.note, e.note].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        return Settle.day(e.date) + (src.map { " · \($0)" } ?? "")
    }

    /// 「买过的价格」 (按用量), newest first: 数量 · 金额 and the unit price (per 斤 / per 个).
    public static func purchases(_ itemId: String, state: FinanceState) -> [Purchase] {
        let unit = state.item(itemId)?.unit
        return buys(itemId, state: state).map { e, l in
            Purchase(title: title(e, l),
                     detail: "\(l.qty.map { Restock.amountText($0, unit: unit) } ?? "—") · \(l.amount.map { MoneyText.text($0, e.currency, state: state) } ?? "没填金额")",
                     price: UnitPrice.text(amount: l.amount, qty: l.qty, unit: unit, currency: e.currency, state: state) ?? "—")
        }
    }

    /// 按产品: one card per spec with its purchases (unit price only with a net content).
    public static func specCards(_ itemId: String, state: FinanceState) -> [SpecCard] {
        let all = buys(itemId, state: state)
        return state.specs.filter { $0.itemId == itemId }.map { sp in
            let mine = all.filter { $0.1.spec == sp.spec }
            return SpecCard(id: sp.id, spec: sp.spec,
                            line: LineForm.specLine(SpecInfo(brand: sp.brand, size: sp.size, sizeUnit: sp.sizeUnit, note: sp.note)),
                            countText: "\(mine.count) 次", status: sp.status,
                            buys: mine.map { e, l in
                                Purchase(title: title(e, l), detail: l.amount.map { MoneyText.text($0, e.currency, state: state) } ?? "—",
                                         price: UnitPrice.specText(amount: l.amount, size: sp.size, unit: sp.sizeUnit, currency: e.currency, state: state) ?? "")
                            })
        }
    }

    /// 区域、记录方式、链接的食材、（备餐）平均生熟比.
    public static func tags(_ itemId: String, state: FinanceState, ingredientName: (String) -> String?, batches: [FrozenPrep]) -> [String] {
        guard let it = state.item(itemId) else { return [] }
        var out = [state.areaName(it.area), it.kind == .product ? "按产品" : "按用量 · " + (it.deductBy == .meal ? "餐食扣" : "手动扣")]
        if let l = state.links.first(where: { $0.itemId == itemId }) { out.append("🔗 \(ingredientName(l.ingredientId) ?? l.ingredientId)") }
        if let p = it.prep { out.append(String(format: "生熟比 ×%.2f（平均）", Settle.prepRatio(p, state: state, batches: batches))) }
        return out
    }

    public static func qtyNote(_ it: StockItem) -> String {
        (it.lowAt.map { "低于 \(Restock.amountText($0, unit: it.unit)) 提醒补货" } ?? "没设补货线") + (it.showRestock ? "" : " · 不在首页提示")
    }

    /// 「最近变动」: the last 8, newest first.
    public static func recentLogs(_ itemId: String, state: FinanceState) -> [LabeledValue] {
        let unit = state.item(itemId)?.unit
        return state.logs.filter { $0.itemId == itemId }.suffix(8).reversed().map { l in
            let note = l.note.flatMap { $0.isEmpty ? nil : $0 }
            let value = l.delta.map { ($0 > 0 ? "+" : $0 < 0 ? "-" : "") + Restock.amountText(abs($0), unit: unit) } ?? l.status?.title ?? ""
            return LabeledValue(Settle.day(l.date) + (note.map { " · \($0)" } ?? ""), value)
        }
    }
}

public enum StockEdits {
    /// − 手动扣 / ＋ 手动加 (never below 0), logged today.
    public static func adjust(_ itemId: String, add: Bool, amount: String, note: String, state: FinanceState, today: String,
                              id: String) -> Result<FinanceChanges, FinanceError> {
        guard var it = state.item(itemId) else { return .failure(FinanceError("找不到物品")) }
        guard let v = Double(amount.trimmingCharacters(in: .whitespaces)), v > 0, v < 1e6 else { return .failure(FinanceError("请输入数量")) }
        if it.unit == .piece && v != v.rounded() { return .failure(FinanceError("个数要是整数")) }
        let d = add ? v : -v
        it.current = max(0, (it.current ?? 0) + d)
        let n = String(note.trimmingCharacters(in: .whitespaces).prefix(30))
        var c = FinanceChanges()
        c.items = [it]
        c.logs = [StockLog(id: id, date: today, itemId: it.id, delta: d, source: .manual, note: n.isEmpty ? "手动" : n)]
        return .success(c)
    }

    /// 「全部用完」.
    public static func useAll(_ itemId: String, state: FinanceState, today: String, id: String) -> Result<FinanceChanges, FinanceError> {
        guard var it = state.item(itemId) else { return .failure(FinanceError("找不到物品")) }
        let now = it.current ?? 0
        guard now > 0 else { return .failure(FinanceError("已经是 0 了")) }
        it.current = 0
        var c = FinanceChanges()
        c.items = [it]
        c.logs = [StockLog(id: id, date: today, itemId: it.id, delta: -now, source: .manual, note: "全部用完")]
        return .success(c)
    }

    /// 「＋ 规格」: name required, no two with the same name; starts 充足.
    public static func addSpec(_ itemId: String, name: String, brand: String, size: String, unit: SizeUnit, note: String,
                               state: FinanceState, id: String) -> Result<FinanceChanges, FinanceError> {
        let n = String(name.trimmingCharacters(in: .whitespaces).prefix(30))
        guard !n.isEmpty else { return .failure(FinanceError("请填写规格名称")) }
        if state.specs.contains(where: { $0.itemId == itemId && $0.spec == n }) { return .failure(FinanceError("已有这个规格")) }
        var sp = StockSpec(id: id, itemId: itemId, spec: n, status: .full)
        let b = brand.trimmingCharacters(in: .whitespaces), t = note.trimmingCharacters(in: .whitespaces), z = size.trimmingCharacters(in: .whitespaces)
        if !b.isEmpty { sp.brand = String(b.prefix(20)) }
        if !z.isEmpty {
            guard let v = Double(z), v > 0, v.isFinite else { return .failure(FinanceError("净含量无效")) }
            sp.size = v; sp.sizeUnit = unit
        }
        if !t.isEmpty { sp.note = String(t.prefix(20)) }
        var c = FinanceChanges(); c.specs = [sp]
        return .success(c)
    }

    /// The three status buttons: changes at once and is logged.
    public static func setStatus(_ specId: String, _ st: StockStatus, state: FinanceState, today: String, id: String) -> FinanceChanges {
        var c = FinanceChanges()
        guard var sp = state.specs.first(where: { $0.id == specId }), sp.status != st else { return c }
        sp.status = st
        c.specs = [sp]
        c.logs = [StockLog(id: id, date: today, itemId: sp.itemId, spec: sp.spec, status: st, source: .manual, note: sp.spec)]
        return c
    }
}

// MARK: 物品设置

extension ItemRules {
    public static func draft(for it: StockItem, state: FinanceState) -> ItemDraft {
        var d = ItemDraft(area: it.area)
        d.name = it.name; d.kind = it.kind; d.unit = it.unit ?? .g; d.deductBy = it.deductBy ?? .manual
        d.lowAt = it.lowAt.map { NumberText.plain($0) } ?? ""
        d.current = NumberText.plain(it.current ?? 0)
        d.ingredientId = state.links.first { $0.itemId == it.id }?.ingredientId
        d.showRestock = it.showRestock
        return d
    }

    /// Same checks as adding; the quantity stays (it only changes through settlement and manual changes).
    public static func update(_ id: String, _ d: ItemDraft, state: FinanceState) -> Result<FinanceChanges, FinanceError> {
        guard let old = state.item(id) else { return .failure(FinanceError("找不到物品")) }
        return build(d, state: state, id: id, existing: old)
    }

    /// 删除物品: when a bill uses it, a second tap.
    public static func delete(_ id: String, confirmed: Bool, state: FinanceState) -> DeleteResult {
        guard state.item(id) != nil else { return .refused("找不到物品") }
        let used = state.entries.contains { ($0.lines ?? []).contains { $0.itemId == id } }
        if used && !confirmed { return .confirm("有账单用到它，再点删除") }
        var c = FinanceChanges(); c.deleteItemIds = [id]
        return .done(c)
    }
}
