import Foundation
import FinanceModel
import HealthDomain

public struct RestockRow: Equatable, Sendable {
    public var item: StockItem
    public var note: String
}

/// Spec「补货判断」.
public enum Restock {
    /// 「950 g」「1.2 kg」「3 个」.
    public static func amountText(_ v: Double, unit: StockUnit?) -> String {
        if unit == .piece { return "\(NumberText.plain((v * 10).rounded() / 10)) 个" }
        if v >= 1000 { return "\(NumberText.plain((v / 1000 * 100).rounded() / 100)) kg" }
        return "\(Int(v.rounded())) g"
    }

    /// nil = nothing to restock (or 「缺货时在区域首页提示」 is off).
    public static func note(_ item: StockItem, specs: [StockSpec]) -> String? {
        guard item.showRestock else { return nil }
        switch item.kind {
        case .qty:
            guard let low = item.lowAt else { return nil }
            let now = item.current ?? 0
            guard now < low else { return nil }
            return now <= 0 ? "没了" : "剩 \(amountText(now, unit: item.unit)) · 低于 \(amountText(low, unit: item.unit))"
        case .product:
            let mine = specs.filter { $0.itemId == item.id }
            if mine.isEmpty { return "还没有规格" }
            if mine.contains(where: { $0.status == .full }) { return nil }
            return mine.contains { $0.status == .low } ? "快没了" : "没了"
        }
    }

    /// 「该补货」 card of an area, in item order.
    public static func list(area: AreaId, state: FinanceState) -> [RestockRow] {
        state.items.filter { $0.area == area }.compactMap { i in note(i, specs: state.specs).map { RestockRow(item: i, note: $0) } }
    }
}

/// 「买过的价格」.
public enum UnitPrice {
    /// By quantity: g → per 斤 (amount ÷ grams × 500); 个 → per piece.
    public static func perUnit(amount: Decimal?, qty: Double?, unit: StockUnit?) -> Decimal? {
        guard let amount, amount > 0, let qty, qty > 0 else { return nil }
        let p = amount / Dec.from(qty) * (unit == .piece ? 1 : 500)
        return Dec.round(p)
    }

    public static func text(amount: Decimal?, qty: Double?, unit: StockUnit?, currency: String, state: FinanceState) -> String? {
        perUnit(amount: amount, qty: qty, unit: unit).map { MoneyText.text($0, currency, state: state) + (unit == .piece ? "/个" : "/斤") }
    }

    /// By spec: amount ÷ net content × 100 (per 100 g / 100 ml), or per piece. Nothing without a net content.
    public static func specText(amount: Decimal?, size: Double?, unit: SizeUnit?, currency: String, state: FinanceState) -> String? {
        guard let amount, amount > 0, let size, size > 0 else { return nil }
        let u = unit ?? .g
        let p = u == .piece ? amount / Dec.from(size) : amount / Dec.from(size) * 100
        return MoneyText.text(p, currency, state: state) + (u == .piece ? "/个" : "/100 \(u.rawValue)")
    }
}
