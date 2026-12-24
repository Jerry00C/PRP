import Foundation
import HealthModel

public enum MacroRules {
    /// kcal = P×4 + C×4 + F×9.
    public static func kcal(protein: Double, carb: Double, fat: Double) -> Double {
        protein * 4 + carb * 4 + fat * 9
    }

    /// Imported ingredients must satisfy the formula within ±1 kcal.
    public static func kcalMatches(_ m: Macro) -> Bool {
        abs(kcal(protein: m.protein, carb: m.carb, fat: m.fat) - m.kcal) <= 1
    }
}

public enum PortionRules {
    public static let maxQty: Double = 10000

    /// nil = 适量 (always valid). g: > 0; 个: positive integer; scoop: positive multiple of 0.5. All ≤ 10000.
    public static func isValid(qty: Double?, kind: UnitKind) -> Bool {
        guard let q = qty else { return true }
        guard q.isFinite, q > 0, q <= maxQty else { return false }
        switch kind {
        case .per100g: return true
        case .piece: return q == q.rounded()
        case .scoop: return q * 2 == (q * 2).rounded()
        }
    }

    /// User-facing reason for an invalid quantity (copy from the mock's meal editor).
    public static func message(kind: UnitKind) -> String {
        switch kind {
        case .per100g: "g 的数量需大于 0"
        case .piece: "个 的数量需为整数"
        case .scoop: "scoop 只能是 0.5 的倍数"
        }
    }
}

public enum NumberText {
    /// JS-like number text: 80 → "80", 83.2 → "83.2", 282.5 → "282.5".
    public static func plain(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(Int64(v)) }
        var s = String(format: "%.6f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}
