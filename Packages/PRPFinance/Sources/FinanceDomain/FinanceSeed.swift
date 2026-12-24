import Foundation
import FinanceModel

public struct FinanceSeedError: Error, Equatable, LocalizedError {
    public var message: String
    public var errorDescription: String? { message }
}

/// First launch: PRP_finance_seed.json only (currencies, categories, stock items, links, prep mapping).
/// No accounts, entries, budgets, specs or quantities are generated.
public enum FinanceSeed {
    static func fail(_ m: String) -> FinanceSeedError { FinanceSeedError(message: m) }

    /// Numbers keep their written digits (5.45 stays 5.45).
    static func decimal(_ v: Any?) -> Decimal? {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return Decimal(string: n.stringValue)
    }

    public static func changes(_ data: Data, today: String, now: String) throws -> FinanceChanges {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              o["type"] as? String == "prp_finance_seed", o["schemaVersion"] as? Int == 1 else {
            throw fail("需要 type 为 prp_finance_seed、schemaVersion 1 的种子文件")
        }
        var c = FinanceChanges()
        let st = o["settings"] as? [String: Any] ?? [:]
        c.settings = FinanceSettings(baseCurrency: "CNY", displayCurrency: st["displayCurrency"] as? String ?? "CNY")

        for x in o["currencies"] as? [[String: Any]] ?? [] {
            guard let code = x["code"] as? String, code.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil,
                  let name = x["name"] as? String, let rate = decimal(x["rateToBase"]), rate > 0 else {
                throw fail("币种需要 3 个大写字母的代码、名称和汇率：\(x["code"] as? String ?? "")")
            }
            c.currencies.append(Currency(code: code, name: name, symbol: x["symbol"] as? String ?? code, rateToBase: rate, updatedAt: now))
        }
        guard c.currencies.contains(where: { $0.code == "CNY" }) else { throw fail("种子缺少基准币种 CNY") }
        c.builtInCurrencies = c.currencies.map(\.code)

        for x in o["categories"] as? [[String: Any]] ?? [] {
            guard let id = x["id"] as? String, let name = x["name"] as? String,
                  let dir = (x["direction"] as? String).flatMap(CategoryDirection.init), let order = x["order"] as? Int else {
                throw fail("分类字段不完整：\(x["id"] as? String ?? "")")
            }
            c.categories.append(FinanceCategory(id: id, name: name, icon: x["icon"] as? String ?? "🏷️", direction: dir, order: order))
        }

        let stock = o["stock"] as? [String: Any] ?? [:]
        for x in stock["items"] as? [[String: Any]] ?? [] {
            guard let id = x["id"] as? String, let area = (x["area"] as? String).map(AreaId.init(rawValue:)), let name = x["name"] as? String,
                  let kind = (x["kind"] as? String).flatMap(StockKind.init) else {
                throw fail("家当物品字段不完整：\(x["id"] as? String ?? "")")
            }
            c.items.append(StockItem(id: id, area: area, name: name, kind: kind,
                                     unit: (x["unit"] as? String).flatMap(StockUnit.init),
                                     deductBy: (x["deductBy"] as? String).flatMap(DeductBy.init),
                                     current: (x["current"] as? NSNumber)?.doubleValue,
                                     lowAt: (x["lowAt"] as? NSNumber)?.doubleValue,
                                     prep: (x["prep"] as? String).flatMap(PrepKey.init),
                                     showRestock: x["showRestock"] as? Bool ?? true))
        }
        let itemIds = Set(c.items.map(\.id))
        for x in stock["ingredientLinks"] as? [[String: Any]] ?? [] {
            guard let item = x["itemId"] as? String, itemIds.contains(item), let ing = x["ingredientId"] as? String else {
                throw fail("食材链接无效：\(x["itemId"] as? String ?? "")")
            }
            c.linksForItems[item] = StockIngredientLink(itemId: item, ingredientId: ing)
        }
        for (k, v) in stock["prepMap"] as? [String: [String: Any]] ?? [:] {
            guard let key = PrepKey(rawValue: k), let p = v["prepItemId"] as? String, let r = v["rawItemId"] as? String,
                  itemIds.contains(p), itemIds.contains(r), let ratio = (v["defaultRatio"] as? NSNumber)?.doubleValue, ratio > 0 else {
                throw fail("备餐对应无效：\(k)")
            }
            c.prepMap.append(PrepMapping(key: key, prepItemId: p, rawItemId: r, defaultRatio: ratio))
        }
        c.prepMap.sort { $0.key.rawValue < $1.key.rawValue }
        c.activeAreas = (stock["activeAreas"] as? [String] ?? []).map(AreaId.init(rawValue:))
        c.startedOn = today
        return c
    }
}
