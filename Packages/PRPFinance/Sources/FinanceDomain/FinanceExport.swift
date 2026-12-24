import Foundation
import FinanceModel
import HealthDomain

// Spec「导出（钱袋只有导出）」: 日期 → 内容（账单明细 / 分类报表）→ 格式（CSV 带 BOM / JSON），有预览.

public enum ExportPreset: String, CaseIterable, Sendable {
    case month, last30, last180, all
    public var title: String { switch self { case .month: "本月"; case .last30: "近 30 天"; case .last180: "近 6 个月"; case .all: "全部数据" } }
    /// nil = open end.
    public func range(today: String) -> (from: String?, to: String?) {
        switch self {
        case .month: return (Periods.month(of: today).from, today)
        case .last30: return (HealthDate.adding(-29, to: today), today)
        case .last180: return (HealthDate.adding(-179, to: today), today)
        case .all: return (nil, nil)
        }
    }
}

public enum ExportContent: String, CaseIterable, Sendable {
    case bills, report
    public var title: String { self == .bills ? "账单明细" : "分类报表" }
    public var hint: String { self == .bills ? "导出这些日期内的每一笔账单。" : "按分类汇总这些日期内的支出和收入。" }
}

public enum ExportFormat: String, CaseIterable, Sendable {
    case csv, json
    public var title: String { self == .csv ? "CSV（Excel 可打开）" : "JSON" }
}

public struct ExportPeriod: Equatable, Sendable {
    public var key: String                // Monday (YYYY-MM-DD) or month (YYYY-MM)
    public var label: String              // 「11/16 周」「2026-11」
    public var from: String
    public var to: String
}

public enum PeriodUnit: String, Sendable { case week, month }

public struct BillExportRow: Equatable, Sendable {
    public var date: String
    public var time: String
    public var direction: EntryDirection
    public var category: String
    public var area: String
    public var note: String
    public var amount: Decimal
    public var currency: String
    public var account: String
    public var accountAmount: Decimal
    public var accountCurrency: String
    public var displayAmount: Decimal     // 折合显示币种, two decimals
}

public struct ReportRow: Equatable, Sendable {
    public var direction: CategoryDirection
    public var category: String
    public var total: Decimal
    public var count: Int
    public var share: Decimal             // % of that direction, two decimals
    public var byPeriod: [String: Decimal]
}

public struct ExportPreview: Equatable, Sendable {
    public var note: String
    public var rows: [LabeledValue]
    public var empty: Bool
    public var emptyText: String { "这段时间没有账单" }
}

public enum FinanceExport {
    public static let schemaVersion = 1

    public static func rangeText(from: String?, to: String?) -> String {
        from == nil && to == nil ? "全部日期" : "\(from ?? "最早") — \(to ?? "最晚")"
    }

    /// 「PRP_bills_<from>_<to>.csv」; an open start is 「all」, an open end is today.
    public static func fileName(_ c: ExportContent, _ f: ExportFormat, from: String?, to: String?, today: String) -> String {
        "PRP_\(c.rawValue)_\(from ?? "all")_\(to ?? today).\(f.rawValue)"
    }

    static func inRange(_ e: Entry, from: String?, to: String?) -> Bool {
        (from == nil || e.date >= from!) && (to == nil || e.date <= to!)
    }

    static func entries(_ state: FinanceState, from: String?, to: String?) -> [Entry] {
        state.entries.filter { $0.direction != .transfer && inRange($0, from: from, to: to) }
            .sorted { ($0.occurredAt, $0.id) < ($1.occurredAt, $1.id) }
    }

    // MARK: 账单明细

    public static func bills(state: FinanceState, from: String?, to: String?) -> [BillExportRow] {
        entries(state, from: from, to: to).map { e in
            let acc = state.account(e.accountId)
            return BillExportRow(date: e.date, time: Bills.time(e), direction: e.direction,
                                 category: CategoryRules.name(e.categoryId, state: state),
                                 area: Recording.areas(of: e, state: state).map { state.areaName($0) }.joined(separator: " + "),
                                 note: e.note ?? "", amount: e.amount, currency: e.currency,
                                 account: Bills.accountName(e.accountId, state: state), accountAmount: e.accountAmount,
                                 accountCurrency: acc?.currency ?? e.currency, displayAmount: Dec.round(Rates.displayValue(e, state: state)))
        }
    }

    public static func billsCSV(state: FinanceState, from: String?, to: String?, today: String) -> String {
        let d = state.settings.displayCurrency
        let heads = ["日期", "时间", "收支", "分类", "区域", "备注", "金额", "币种", "账户", "计入账户金额", "账户币种", "折合 \(d)"]
        let rows = bills(state: state, from: from, to: to).map { r in
            [r.date, r.time, r.direction == .income ? "收入" : "支出", r.category, r.area, r.note, plain(r.amount), r.currency,
             r.account, plain(r.accountAmount), r.accountCurrency, plain(r.displayAmount)]
        }
        return csv(heads, rows)
    }

    public static func billsJSON(state: FinanceState, from: String?, to: String?, today: String, exportedAt: String) throws -> Data {
        let d = state.settings.displayCurrency
        let rows: [[String: JSONValue]] = bills(state: state, from: from, to: to).map { r in
            ["date": .string(r.date), "time": .string(r.time), "direction": .string(r.direction.rawValue), "category": .string(r.category),
             "area": .string(r.area), "note": .string(r.note), "amount": .number(r.amount), "currency": .string(r.currency),
             "account": .string(r.account), "accountAmount": .number(r.accountAmount), "accountCurrency": .string(r.accountCurrency),
             "amount_\(d)": .number(r.displayAmount)]
        }
        var o = header("prp_dollar_bills", state: state, from: from, to: to, today: today, exportedAt: exportedAt)
        o["bills"] = .array(rows.map { .object($0) })
        return try encode(.object(o))
    }

    // MARK: 分类报表

    /// ≤ 92 days (about 3 months) → weeks starting Monday; longer → months. An open start begins at the first bill.
    public static func periods(state: FinanceState, from: String?, to: String?, today: String) -> (unit: PeriodUnit, list: [ExportPeriod]) {
        let start = from ?? (entries(state, from: nil, to: to).first?.date ?? today)
        let end = to ?? today
        guard start <= end else { return (.week, []) }
        var days = 1, x = start
        while x < end && days <= 93 { x = HealthDate.adding(1, to: x); days += 1 }
        var out: [ExportPeriod] = []
        if days <= 92 {
            var w = HealthDate.monday(of: start)
            while w <= end {
                out.append(ExportPeriod(key: w, label: w.dropFirst(5).replacingOccurrences(of: "-", with: "/") + " 周",
                                        from: w, to: HealthDate.adding(6, to: w)))
                w = HealthDate.adding(7, to: w)
            }
            return (.week, out)
        }
        var m = Periods.month(of: start)
        while m.from <= end {
            let key = String(m.from.prefix(7))
            out.append(ExportPeriod(key: key, label: key, from: m.from, to: m.to))
            m = Periods.month(of: HealthDate.adding(1, to: m.to))
        }
        return (.month, out)
    }

    /// One row per direction + category name: 合计、笔数、占比 %, and one value per period. 支出 first, largest first.
    public static func report(state: FinanceState, from: String?, to: String?, today: String) -> [ReportRow] {
        let ps = periods(state: state, from: from, to: to, today: today).list
        var rows: [String: ReportRow] = [:], keys: [String] = []
        for e in entries(state, from: from, to: to) {
            let dir: CategoryDirection = e.direction == .income ? .income : .expense
            let name = CategoryRules.name(e.categoryId, state: state)
            let k = "\(dir.rawValue)|\(name)"
            if rows[k] == nil {
                keys.append(k)
                rows[k] = ReportRow(direction: dir, category: name, total: 0, count: 0, share: 0,
                                    byPeriod: Dictionary(uniqueKeysWithValues: ps.map { ($0.key, Decimal(0)) }))
            }
            let v = Rates.displayValue(e, state: state)
            rows[k]!.total += v
            rows[k]!.count += 1
            if let p = ps.first(where: { e.date >= $0.from && e.date <= $0.to }) { rows[k]!.byPeriod[p.key, default: 0] += v }
        }
        var totals: [CategoryDirection: Decimal] = [:]
        for r in rows.values { totals[r.direction, default: 0] += r.total }
        return keys.map { k -> ReportRow in
            var r = rows[k]!
            let t = totals[r.direction] ?? 0
            r.share = t > 0 ? Dec.round(r.total / t * 100) : 0
            r.total = Dec.round(r.total)
            r.byPeriod = r.byPeriod.mapValues { Dec.round($0) }
            return r
        }.sorted { a, b in
            if a.direction != b.direction { return a.direction == .expense }
            return a.total != b.total ? a.total > b.total : a.category < b.category
        }
    }

    public static func reportCSV(state: FinanceState, from: String?, to: String?, today: String) -> String {
        let d = state.settings.displayCurrency
        let ps = periods(state: state, from: from, to: to, today: today).list
        let heads = ["收支", "分类", "合计 \(d)", "笔数", "占比 %"] + ps.map(\.label)
        let rows = report(state: state, from: from, to: to, today: today).map { r in
            [r.direction == .income ? "收入" : "支出", r.category, plain(r.total), "\(r.count)", plain(r.share)]
                + ps.map { plain(r.byPeriod[$0.key] ?? 0) }
        }
        return csv(heads, rows)
    }

    public static func reportJSON(state: FinanceState, from: String?, to: String?, today: String, exportedAt: String) throws -> Data {
        let p = periods(state: state, from: from, to: to, today: today)
        var o = header("prp_dollar_report", state: state, from: from, to: to, today: today, exportedAt: exportedAt)
        o["periodUnit"] = .string(p.unit.rawValue)
        o["periods"] = .array(p.list.map { .object(["key": .string($0.key), "from": .string($0.from), "to": .string($0.to)]) })
        o["byCategory"] = .array(report(state: state, from: from, to: to, today: today).map { r in
            .object(["direction": .string(r.direction.rawValue), "category": .string(r.category), "total": .number(r.total),
                     "count": .int(r.count), "sharePct": .number(r.share), "byPeriod": .object(r.byPeriod.mapValues { .number($0) })])
        })
        return try encode(.object(o))
    }

    // MARK: 预览

    public static func preview(_ c: ExportContent, state: FinanceState, from: String?, to: String?, today: String) -> ExportPreview {
        let d = state.settings.displayCurrency
        let list = entries(state, from: from, to: to)
        var note = "\(rangeText(from: from, to: to)) · 金额折合 \(d)"
        switch c {
        case .bills:
            let out = list.filter { $0.direction == .expense }.reduce(Decimal(0)) { $0 + Rates.displayValue($1, state: state) }
            let inc = list.filter { $0.direction == .income }.reduce(Decimal(0)) { $0 + Rates.displayValue($1, state: state) }
            return ExportPreview(note: note, rows: [
                LabeledValue("账单", "\(list.count) 笔"),
                LabeledValue("支出合计", MoneyText.text(out, d, state: state)),
                LabeledValue("收入合计", MoneyText.text(inc, d, state: state)),
                LabeledValue("标了区域", "\(list.filter { !Recording.areas(of: $0, state: state).isEmpty }.count) 笔"),
            ], empty: list.isEmpty)
        case .report:
            let p = periods(state: state, from: from, to: to, today: today)
            note += " · 另有\(p.unit == .week ? "每周" : "每月")一列（\(p.list.count) 列）"
            let rows = report(state: state, from: from, to: to, today: today).prefix(8).map {
                LabeledValue("\($0.direction == .income ? "收入" : "支出") · \($0.category)",
                             "\(MoneyText.text($0.total, d, state: state, decimals: 0)) · \($0.count) 笔")
            }
            return ExportPreview(note: note, rows: Array(rows), empty: list.isEmpty)
        }
    }

    // MARK: file helpers

    /// 「1234.50」: two decimals, no grouping.
    public static func plain(_ v: Decimal) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US"); f.usesGroupingSeparator = false
        f.minimumFractionDigits = 2; f.maximumFractionDigits = 2; f.roundingMode = .halfUp
        return f.string(from: NSDecimalNumber(decimal: v)) ?? "\(v)"
    }

    public static func quote(_ v: String) -> String {
        v.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v
    }

    /// UTF-8 with a BOM so Excel reads the Chinese headers.
    public static func csv(_ heads: [String], _ rows: [[String]]) -> String {
        "\u{FEFF}" + ([heads] + rows).map { $0.map(quote).joined(separator: ",") }.joined(separator: "\n")
    }

    static func header(_ type: String, state: FinanceState, from: String?, to: String?, today: String, exportedAt: String) -> [String: JSONValue] {
        ["type": .string(type), "schemaVersion": .int(schemaVersion), "exportedAt": .string(exportedAt),
         "period": .object(["from": from.map { .string($0) } ?? .null, "to": .string(to ?? today)]),
         "displayCurrency": .string(state.settings.displayCurrency),
         "rates": .object(Dictionary(uniqueKeysWithValues: state.currencies.map { ($0.code, JSONValue.number($0.rateToBase)) }))]
    }

    static func encode(_ v: JSONValue) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(v)
    }
}

/// A small JSON tree, so keys like `amount_CNY` can follow the display currency.
public indirect enum JSONValue: Encodable, Equatable, Sendable {
    case string(String), number(Decimal), int(Int), null
    case array([JSONValue]), object([String: JSONValue])

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .string(let s): var c = encoder.singleValueContainer(); try c.encode(s)
        case .number(let d): var c = encoder.singleValueContainer(); try c.encode(d)
        case .int(let i): var c = encoder.singleValueContainer(); try c.encode(i)
        case .null: var c = encoder.singleValueContainer(); try c.encodeNil()
        case .array(let a): var c = encoder.unkeyedContainer(); for x in a { try c.encode(x) }
        case .object(let o):
            var c = encoder.container(keyedBy: Key.self)
            for (k, v) in o { try c.encode(v, forKey: Key(k)) }
        }
    }

    struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}
