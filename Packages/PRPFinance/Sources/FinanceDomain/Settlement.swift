import Foundation
import FinanceModel
import HealthModel
import HealthDomain

// Spec 家当「结算」: stock changes only here (plus manual adjustments). Health is read only: its logged meals
// and its frozen-prep batches.

/// What settlement reads from Health.
public struct SettleInput: Sendable {
    public var meals: [Meal]
    public var batches: [FrozenPrep]
    public init(meals: [Meal], batches: [FrozenPrep]) { self.meals = meals; self.batches = batches }
}

public struct SettleWindow: Equatable, Sendable {
    public var from: String       // the day after the last cutoff (or the first day of use)
    public var latest: String     // yesterday
    public init(from: String, latest: String) { self.from = from; self.latest = latest }
}

public struct SettleStatus: Equatable, Sendable {
    public var text: String       // 「上次结算到 11/13 周五」
    public var button: String     // 「结算 ›」「已结算到昨天」「明天可以结算」
    public var enabled: Bool
}

public enum SettleGroup: String, CaseIterable, Sendable {
    case incoming, prep, meal, ask
    public var title: String {
        switch self { case .incoming: "入库 · 来自账单"; case .prep: "冷冻备餐 · 来自 Health"; case .meal: "消耗 · 来自餐食"; case .ask: "状态确认" }
    }
    public var subtitle: String {
        switch self {
        case .incoming: "记账时填的物品"
        case .prep: "做一批：加熟重、扣生料（生熟比用平均）"
        case .meal: "按 Log 的餐自动算，可以改"
        case .ask: "这段时间的餐用到了这些东西，还剩多少？"
        }
    }
}

public struct SettleRow: Equatable, Sendable, Identifiable {
    public var id: String
    public var group: SettleGroup
    public var itemId: String
    public var delta: Double?           // 按用量
    public var spec: String?            // 按产品
    public var status: StockStatus?
    public var info: SpecInfo?          // a new spec from a bill
    public var source: String
    public var on = true
}

public struct SettleResult: Equatable, Sendable {
    public var changes: FinanceChanges
    public var count: Int
    public var toast: String
}

public enum Settle {
    /// 「11/13 周五」.
    public static func day(_ d: String) -> String { "\(HealthDate.short(d)) \(FinanceDates.weekday(d))" }

    static func yesterday(_ today: String) -> String { HealthDate.adding(-1, to: today) }

    /// The first day not settled yet.
    public static func nextFrom(state: FinanceState) -> String? {
        state.lastCutoff.map { HealthDate.adding(1, to: $0) } ?? state.startedOn
    }

    /// Cutoffs that can be picked: from the first unsettled day to yesterday; nil when there is none.
    public static func window(state: FinanceState, today: String) -> SettleWindow? {
        guard let from = nextFrom(state: state), from <= yesterday(today) else { return nil }
        return SettleWindow(from: from, latest: yesterday(today))
    }

    public static func isValid(_ cutoff: String, _ w: SettleWindow) -> Bool { cutoff >= w.from && cutoff <= w.latest }

    public static func status(state: FinanceState, today: String) -> SettleStatus {
        let text = state.lastCutoff.map { "上次结算到 \(day($0))" }
            ?? state.startedOn.map { "还没有结算 · 从 \(day($0))开始算" } ?? "还没有结算"
        if window(state: state, today: today) != nil { return SettleStatus(text: text, button: "结算 ›", enabled: true) }
        // Never settled and started today (user, 2026-11-22): tomorrow.
        return SettleStatus(text: text, button: state.lastCutoff == nil ? "明天可以结算" : "已结算到昨天", enabled: false)
    }

    public static func rangeText(from: String, cutoff: String) -> String {
        "范围 \(day(from)) – \(day(cutoff))。今天的记录留到下次。结算后改这段时间的账单或餐食，家当不会跟着变。"
    }

    public static func confirmText(_ rows: [SettleRow]) -> String { "确认结算 · \(rows.filter(\.on).count) 条" }

    /// 「这天家当已结算 …」 when a bill on a settled day changes.
    public static func settledNote(_ date: String, state: FinanceState) -> String? {
        guard let c = state.lastCutoff, date <= c else { return nil }
        return "这天家当已结算，库存不会跟着变，需要的话去家当里手动调整"
    }

    static func prepType(_ k: PrepKey) -> FrozenPrepType {
        switch k { case .chicken: .chickenMince; case .rice: .rice; case .beef: .beef }
    }

    /// Average raw → cooked ratio over all batches of that prep; the seed's default without a batch.
    public static func prepRatio(_ k: PrepKey, state: FinanceState, batches: [FrozenPrep]) -> Double {
        let bs = batches.filter { $0.type == prepType(k) && $0.rawG > 0 }
        if bs.isEmpty { return state.prepMap.first { $0.key == k }?.defaultRatio ?? 1 }
        return bs.reduce(0) { $0 + $1.cookedG / $1.rawG } / Double(bs.count)
    }

    /// The four groups for from…cutoff.
    public static func rows(state: FinanceState, health: SettleInput, from: String, cutoff: String) -> [SettleRow] {
        let r = FinanceRange(from: from, to: cutoff)
        var out: [SettleRow] = []
        func add(_ g: SettleGroup, _ itemId: String, delta: Double? = nil, spec: String? = nil, status: StockStatus? = nil,
                 info: SpecInfo? = nil, _ source: String) {
            out.append(SettleRow(id: "\(g.rawValue).\(out.count)", group: g, itemId: itemId, delta: delta, spec: spec, status: status,
                                 info: info, source: source))
        }

        // 入库 · 来自账单
        for e in state.entries.filter({ r.contains($0.date) && !($0.lines ?? []).isEmpty }).sorted(by: { ($0.occurredAt, $0.id) < ($1.occurredAt, $1.id) }) {
            let src = "\(day(e.date)) \(e.note.flatMap { $0.isEmpty ? nil : $0 } ?? CategoryRules.name(e.categoryId, state: state))"
            for l in e.lines ?? [] {
                guard let it = state.item(l.itemId) else { continue }
                switch it.kind {
                case .qty: if let q = l.qty { add(.incoming, it.id, delta: q, src) }
                case .product: if let sp = l.spec { add(.incoming, it.id, spec: sp, status: l.status ?? .full, info: l.specInfo, src) }
                }
            }
        }

        // 冷冻备餐 · 来自 Health
        for b in health.batches.filter({ r.contains($0.date) }).sorted(by: { ($0.date, $0.id) < ($1.date, $1.id) }) {
            guard let m = state.prepMap.first(where: { prepType($0.key) == b.type }) else { continue }
            if state.item(m.prepItemId) != nil { add(.prep, m.prepItemId, delta: b.cookedG, "\(day(b.date)) 做了一批 · 熟重") }
            if state.item(m.rawItemId) != nil { add(.prep, m.rawItemId, delta: -b.rawG, "\(day(b.date)) 做备餐用掉 · 生重") }
        }

        // 消耗 · 来自餐食 and 状态确认: logged meals, through the links; 适量 (no qty) does not count.
        var use: [String: Double] = [:], useOrder: [String] = [], asked: [String: Int] = [:]
        for m in health.meals.filter({ r.contains($0.date) && $0.skipped != true }).sorted(by: { $0.id < $1.id }) {
            guard m.isLogged, let items = m.logged?.items else { continue }
            for p in items {
                guard let q = p.qty else { continue }
                for link in state.links where link.ingredientId == p.ingredientId {
                    guard let it = state.item(link.itemId) else { continue }
                    if it.kind == .qty && it.deductBy == .meal {
                        if use[it.id] == nil { useOrder.append(it.id) }
                        use[it.id, default: 0] += q * (it.prep.map { prepRatio($0, state: state, batches: health.batches) } ?? 1)
                    } else if it.kind == .product {
                        asked[it.id, default: 0] += 1
                    }
                }
            }
        }
        for id in useOrder { add(.meal, id, delta: -(use[id]!).rounded(), "\(day(from))–\(day(cutoff)) 的餐") }
        for it in state.items where it.kind == .product && asked[it.id] != nil {
            for sp in state.specs.filter({ $0.itemId == it.id }).sorted(by: { $0.spec < $1.spec }) {
                add(.ask, it.id, spec: sp.spec, status: sp.status, "餐里用到 \(asked[it.id]!) 次")
            }
        }
        return out
    }

    /// 「确认结算」: the checked rows in order (quantities never below 0), a log per row dated the cutoff, a Settlement,
    /// and lastCutoff = cutoff. With nothing checked it only moves the cutoff on.
    public static func apply(_ rows: [SettleRow], state: FinanceState, from: String, cutoff: String, settledAt: String,
                             newId: (String) -> String) -> SettleResult {
        var s = state
        var c = FinanceChanges()
        var n = 0
        for r in rows where r.on {
            guard var it = s.item(r.itemId) else { continue }
            if let d = r.delta {
                it.current = max(0, (it.current ?? 0) + d)
                s.apply({ var x = FinanceChanges(); x.items = [it]; return x }())
                c.items.removeAll { $0.id == it.id }; c.items.append(it)
                c.logs.append(StockLog(id: newId("log\(n)"), date: cutoff, itemId: it.id, delta: d, source: .settle, note: r.source))
            } else if let name = r.spec, let st = r.status {
                var sp = s.specs.first { $0.itemId == it.id && $0.spec == name }
                    ?? StockSpec(id: newId("spec\(n)"), itemId: it.id, spec: name, brand: r.info?.brand, size: r.info?.size,
                                 sizeUnit: r.info?.size == nil ? nil : (r.info?.sizeUnit ?? .g), note: r.info?.note, status: st)
                sp.status = st
                s.apply({ var x = FinanceChanges(); x.specs = [sp]; return x }())
                c.specs.removeAll { $0.id == sp.id }; c.specs.append(sp)
                c.logs.append(StockLog(id: newId("log\(n)"), date: cutoff, itemId: it.id, spec: name, status: st, source: .settle, note: name))
            } else { continue }
            n += 1
        }
        c.settlements = [Settlement(id: newId("settle"), from: from, cutoff: cutoff, settledAt: settledAt, rowCount: n)]
        c.lastCutoff = cutoff
        return SettleResult(changes: c, count: n, toast: "已结算到 \(day(cutoff)) · \(n) 条")
    }
}
