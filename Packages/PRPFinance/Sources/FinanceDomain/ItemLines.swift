import Foundation
import FinanceModel

/// 选物品: switch between the visible areas that have items, pick several items (across areas).
public enum ItemPicker {
    public static func areas(state: FinanceState) -> [AreaId] {
        StockAreas.visible(state).map(\.id).filter { a in state.items.contains { $0.area == a } }
    }

    /// 按用量 first, then 按产品; by name (pinyin) within each.
    public static func items(in area: AreaId, state: FinanceState) -> [StockItem] {
        state.items.filter { $0.area == area }.sorted {
            if $0.kind != $1.kind { return $0.kind == .qty }
            return $0.name.compare($1.name, locale: Locale(identifier: "zh_Hans")) == .orderedAscending
        }
    }

    public static func hint(_ it: StockItem) -> String {
        it.kind == .product ? "填规格和状态" : (it.unit == .piece ? "填个数" : "填重量")
    }

    public static func toggle(_ id: String, _ sel: [String]) -> [String] {
        sel.contains(id) ? sel.filter { $0 != id } : sel + [id]
    }

    public static func areaLabel(_ a: AreaId, selection: [String], state: FinanceState) -> String {
        let n = selection.filter { state.item($0)?.area == a }.count
        let name = state.areaName(a)
        return n > 0 ? "\(name) · \(n)" : name
    }

    public static func fillText(_ sel: [String]) -> String { "填写 \(sel.count) 个物品 ›" }
}

/// One card of 填写物品 (text as typed).
public struct LineCard: Equatable, Sendable {
    public var itemId: String
    public var qty = ""
    public var amount = ""
    public var note = ""
    public var spec = ""
    public var brand = ""
    public var size = ""
    public var sizeUnit = SizeUnit.g
    public var specNote = ""
    public var status = StockStatus.full
    public init(itemId: String) { self.itemId = itemId }
}

/// A spec used before: from 规格表 or an earlier bill.
public struct KnownSpec: Equatable, Sendable {
    public var spec: String
    public var info: SpecInfo?
    /// true = already in 规格表 (the line then needs no brand / size).
    public var inTable: Bool
}

/// 填写物品: cards → entry lines, with the checks of Spec「记一笔面板 → 添加物品」.
public enum LineForm {
    public static func cards(for sel: [String]) -> [LineCard] { sel.map { LineCard(itemId: $0) } }

    /// Back from 选物品: keep the cards (and extra specs) of items still picked, add cards for new picks.
    public static func cards(for sel: [String], keeping old: [LineCard]) -> [LineCard] {
        sel.flatMap { id in
            let kept = old.filter { $0.itemId == id }
            return kept.isEmpty ? [LineCard(itemId: id)] : kept
        }
    }

    /// 「＋ 同一产品的另一个规格」: a new card for the same product right after this one.
    public static func addSpec(after i: Int, _ cards: [LineCard]) -> [LineCard] {
        var c = cards; c.insert(LineCard(itemId: cards[i].itemId), at: i + 1); return c
    }

    public static func isAnotherSpec(_ i: Int, _ cards: [LineCard]) -> Bool {
        cards.prefix(i).contains { $0.itemId == cards[i].itemId }
    }

    public static func remove(at i: Int, _ cards: [LineCard]) -> [LineCard] {
        var c = cards; if c.indices.contains(i) { c.remove(at: i) }; return c
    }

    public static func submitText(_ cards: [LineCard]) -> String { "加到账单 · \(cards.count)" }

    /// Earlier bills (most recent first), then 规格表 specs not seen in a bill; one per name.
    public static func knownSpecs(_ itemId: String, state: FinanceState) -> [KnownSpec] {
        let table = state.specs.filter { $0.itemId == itemId }
        var out: [KnownSpec] = []
        func add(_ name: String, _ info: SpecInfo?) {
            guard !out.contains(where: { $0.spec == name }) else { return }
            if let t = table.first(where: { $0.spec == name }) {
                out.append(KnownSpec(spec: name, info: SpecInfo(brand: t.brand, size: t.size, sizeUnit: t.sizeUnit, note: t.note), inTable: true))
            } else {
                out.append(KnownSpec(spec: name, info: info, inTable: false))
            }
        }
        for e in state.entries.sorted(by: { ($0.occurredAt, $0.id) > ($1.occurredAt, $1.id) }) {
            for l in e.lines ?? [] where l.itemId == itemId { if let sp = l.spec { add(sp, l.specInfo) } }
        }
        for t in table { add(t.spec, nil) }
        return out
    }

    /// 「Skippy · 340 g · 颗粒款」; nil when there is nothing to show.
    public static func specLine(_ info: SpecInfo?) -> String? {
        guard let info else { return nil }
        let size = info.size.map { "\(NumberFormatter.localizedString(from: NSNumber(value: $0), number: .decimal).replacingOccurrences(of: ",", with: "")) \((info.sizeUnit ?? .g).rawValue)" }
        let parts = [info.brand, size, info.note].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    public static func pickSpec(_ name: String, _ c: LineCard) -> LineCard { var c = c; c.spec = name; return c }

    public static func known(_ c: LineCard, state: FinanceState) -> KnownSpec? {
        let name = c.spec.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : knownSpecs(c.itemId, state: state).first { $0.spec == name }
    }

    public static func isKnown(_ c: LineCard, state: FinanceState) -> Bool { known(c, state: state) != nil }

    /// Reads the cards and adds them to the bill (Recording.addLines checks duplicates and raises the total).
    public static func apply(_ cards: [LineCard], to x: EntryDraft, state: FinanceState) -> Result<EntryDraft, RecordError> {
        var lines: [EntryLine] = []
        for c in cards {
            guard let it = state.item(c.itemId) else { return .failure(RecordError(message: "找不到物品")) }
            let fail = { (m: String) in Result<EntryDraft, RecordError>.failure(RecordError(message: "\(it.name)：\(m)")) }
            var l = EntryLine(itemId: it.id)
            let am = c.amount.trimmingCharacters(in: .whitespaces)
            if !am.isEmpty {
                guard let v = Decimal(string: am), v >= 0, v < 10_000_000 else { return fail("金额无效") }
                l.amount = v
            }
            let note = c.note.trimmingCharacters(in: .whitespaces)
            l.note = note.isEmpty ? nil : String(note.prefix(20))
            switch it.kind {
            case .qty:
                guard let q = Double(c.qty.trimmingCharacters(in: .whitespaces)), q > 0, q.isFinite,
                      it.unit != .piece || q == q.rounded() else { return fail(it.unit == .piece ? "个数要是整数" : "请填写重量") }
                l.qty = q
            case .product:
                let name = String(c.spec.trimmingCharacters(in: .whitespaces).prefix(30))
                guard !name.isEmpty else { return fail("请填写规格名称") }
                l.spec = name
                l.status = c.status
                if (x.lines + lines).contains(where: { $0.itemId == it.id && $0.spec == name }) { return fail("同一个规格填了两次") }
                if let k = known(c, state: state) {
                    l.specInfo = k.inTable ? nil : k.info
                } else {
                    var info = SpecInfo()
                    let brand = c.brand.trimmingCharacters(in: .whitespaces), note = c.specNote.trimmingCharacters(in: .whitespaces)
                    let size = c.size.trimmingCharacters(in: .whitespaces)
                    if !size.isEmpty {
                        guard let v = Double(size), v > 0, v.isFinite else { return fail("净含量无效") }
                        info.size = v; info.sizeUnit = c.sizeUnit
                    }
                    if !brand.isEmpty { info.brand = String(brand.prefix(20)) }
                    if !note.isEmpty { info.note = String(note.prefix(20)) }
                    l.specInfo = info == SpecInfo() ? nil : info
                }
            }
            lines.append(l)
        }
        return Recording.addLines(lines, to: x, state: state)
    }
}

/// The new-item form (「＋ 新物品」; the same fields as 物品设置).
public struct ItemDraft: Equatable, Sendable {
    public var name = ""
    public var area: AreaId
    public var kind = StockKind.qty
    public var unit = StockUnit.g
    public var deductBy = DeductBy.manual
    public var lowAt = ""
    public var current = ""
    public var ingredientId: String?
    public var showRestock = true
    public init(area: AreaId) { self.area = area }
}

public struct IngredientChoice: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var takenByQty: Bool
    public var label: String { takenByQty ? "\(name)（已链接到别的按用量物品）" : name }
}

public enum ItemRules {
    /// Health ingredients to link; those already linked to another 按用量 item are marked.
    public static func ingredientChoices(_ ingredients: [(id: String, name: String)], itemId: String?, state: FinanceState) -> [IngredientChoice] {
        let taken = Set(state.links.filter { $0.itemId != itemId && state.item($0.itemId)?.kind == .qty }.map(\.ingredientId))
        return ingredients.map { IngredientChoice(id: $0.id, name: $0.name, takenByQty: taken.contains($0.id)) }
    }

    public static func add(_ d: ItemDraft, state: FinanceState, newId: String) -> Result<FinanceChanges, FinanceError> {
        build(d, state: state, id: newId, existing: nil)
    }

    /// Checks of 添加物品 / 物品设置. A new item takes 「现在大约有」; an existing one keeps its quantity.
    static func build(_ d: ItemDraft, state: FinanceState, id: String, existing: StockItem?) -> Result<FinanceChanges, FinanceError> {
        let name = String(d.name.trimmingCharacters(in: .whitespaces).prefix(20))
        guard !name.isEmpty else { return .failure(FinanceError("请填写名称")) }
        guard state.stockArea(d.area) != nil else { return .failure(FinanceError("选一个区域")) }
        if state.items.contains(where: { $0.id != id && $0.area == d.area && $0.name == name }) { return .failure(FinanceError("已有「\(name)」")) }
        var item = existing ?? StockItem(id: id, area: d.area, name: name, kind: d.kind, showRestock: d.showRestock)
        item.area = d.area; item.name = name; item.kind = d.kind; item.showRestock = d.showRestock
        if d.kind == .qty {
            if let ing = d.ingredientId,
               state.links.contains(where: { $0.itemId != id && $0.ingredientId == ing && state.item($0.itemId)?.kind == .qty }) {
                return .failure(FinanceError("这个食材已链接到别的按用量物品"))
            }
            if d.deductBy == .meal && d.ingredientId == nil { return .failure(FinanceError("餐食扣需要先链接 Health 食材")) }
            func number(_ s: String) -> Double?? {
                let t = s.trimmingCharacters(in: .whitespaces)
                if t.isEmpty { return .some(nil) }
                guard let v = Double(t), v >= 0, v < 1e9 else { return nil }
                return .some(v)
            }
            guard let low = number(d.lowAt), let now = number(d.current) else { return .failure(FinanceError("请输入有效数量")) }
            item.unit = d.unit; item.deductBy = d.deductBy; item.lowAt = low
            if existing == nil { item.current = now ?? 0 } else if item.current == nil { item.current = 0 }
        } else {
            item.unit = nil; item.deductBy = nil; item.lowAt = nil; item.current = nil
        }
        var c = FinanceChanges()
        c.items = [item]
        if existing != nil || d.ingredientId != nil {
            c.linksForItems[id] = .some(d.ingredientId.map { StockIngredientLink(itemId: id, ingredientId: $0) })
        }
        return .success(c)
    }
}
