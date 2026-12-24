import SwiftUI
import FinanceModel
import FinanceDomain
import HealthDomain

// 钱袋「账单」「统计」, the 首页 tabs and Export (Spec 钱袋). Rules come from FinanceDomain (Bills, Stats, FinanceExport).

enum FinanceColors {
    static let warn = Color(red: 0xd6 / 255, green: 0xad / 255, blue: 0x55 / 255)     // ≥ 80 %
    static let over = Color(red: 0xe3 / 255, green: 0x9a / 255, blue: 0x7b / 255)     // 超支
    static let income = Color(red: 0x4f / 255, green: 0x7d / 255, blue: 0x5c / 255)
    /// 支出构成 (mock finColors); the first is the theme accent.
    static func slice(_ i: Int, _ t: Theme) -> Color {
        [t.accent, Color(red: 0xc9 / 255, green: 0x8a / 255, blue: 0x5e / 255), warn, Color(red: 0x8a / 255, green: 0xa5 / 255, blue: 0x96 / 255),
         Color(red: 0xb9 / 255, green: 0xb2 / 255, blue: 0xa4 / 255), Color(red: 0x8f / 255, green: 0xa7 / 255, blue: 0xc7 / 255)][min(i, 5)]
    }
    static func level(_ l: BudgetLevel, _ t: Theme) -> Color { l == .over ? over : l == .warning ? warn : t.accent }
}

struct CategoryIcon: View {
    let icon: String
    @EnvironmentObject var app: AppModel
    var body: some View {
        Text(icon).font(.system(size: 16)).frame(width: 34, height: 34).background(app.theme.soft, in: Circle())
    }
}

/// One bill: icon, note or category, 「账户 · 币种 · 时间 · 区域」, amount (and 「计入 ¥x」).
struct BillRowView: View {
    let row: BillRow
    let action: () -> Void
    @EnvironmentObject var app: AppModel
    var body: some View {
        ListRowButton(action: action) {
            CategoryIcon(icon: row.icon)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                SubText(row.subtitle, size: 11).lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(row.amount).font(.system(size: 14, weight: .semibold)).foregroundStyle(row.income ? FinanceColors.income : app.theme.ink)
                if let a = row.accountAmount { SubText(a, size: 10) }
            }
        }.accessibilityIdentifier("bill.\(row.id)")
    }
}

/// Bills grouped by day with 「11月18日 · 周三 · 支出 ¥x」 headers.
struct BillDaysView: View {
    let days: [BillDay]
    @ObservedObject var model: FinanceController
    var body: some View {
        ForEach(days, id: \.date) { day in
            HStack { SubText(day.title, size: 11); Spacer(); SubText(day.spentText, size: 11) }
                .padding(.top, 10).accessibilityElement(children: .combine).accessibilityIdentifier("day.\(day.date)")
            ForEach(day.rows) { r in BillRowView(row: r) { model.dialog = .billDetail(r.id) } }
        }
    }
}

// MARK: - 首页 tabs

struct WalletHomeTabs: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        Segmented(theme: t, options: WalletHomeTab.allCases.map { ($0, $0.rawValue) }, selection: $model.homeTab)
            .accessibilityIdentifier("home.tabs")
        switch model.homeTab {
        case .budgets:
            let rows = HomeTabs.categoryBudgets(state: model.state, today: model.today)
            if rows.isEmpty {
                Card(theme: t) {
                    SubText("还没有设分类预算。")
                    Button("＋ 设置预算") { model.dialog = .budget }.prpButton(t, .light).accessibilityIdentifier("home.setBudget")
                }
            } else {
                HStack { SubText("本周 · 周一到周日"); Spacer(); Button("设置 ›") { model.dialog = .budget }.font(.system(size: 13)).accessibilityIdentifier("home.budgetSettings") }
                Card(theme: t) {
                    ForEach(rows) { r in CategoryBudgetView(row: r) }
                }
            }
        case .recent:
            Card(theme: t) {
                let days = HomeTabs.recent(state: model.state, today: model.today)
                if days.isEmpty { SubText("还没有账单") } else { VStack(spacing: 0) { BillDaysView(days: days, model: model) } }
            }
            Button("全部账单 ›") { app.selectTab("fin.bills") }.prpButton(t, .ghost, block: true).accessibilityIdentifier("home.allBills")
        }
    }
}

struct CategoryBudgetView: View {
    let row: CategoryBudgetRow
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(row.icon).font(.system(size: 17))
            VStack(alignment: .leading, spacing: 5) {
                HStack { Text(row.name).font(.system(size: 14, weight: .semibold)); Spacer(); SubText(row.spentText, size: 12) }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(app.theme.soft)
                        Capsule().fill(FinanceColors.level(row.level, app.theme)).frame(width: g.size.width * row.ratio)
                    }
                }.frame(height: 6)
                SubText(row.footText, size: 11, color: row.level == .over ? HealthColors.warn : nil)
            }
        }.accessibilityElement(children: .combine).accessibilityIdentifier("home.budget.\(row.name)")
    }
}

// MARK: - 账单

struct BillsPage: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let q = model.billQuery
        let list = Bills.list(q, state: model.state, today: model.today)
        PageTitle("账单") { CurrencySwitch(model: model) }
        TextField("搜索备注、分类、物品、规格", text: $model.billQuery.text).font(.system(size: 14)).padding(.horizontal, 12).frame(minHeight: 42)
            .background(t.paper, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(t.line))
            .submitLabel(.search).accessibilityLabel("搜索账单").accessibilityIdentifier("bills.search")
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(BillPeriod.allCases, id: \.self) { p in
                    ChipButton(label: p.title, selected: q.period == p, small: true) { setPeriod(p) }.accessibilityIdentifier("bills.period.\(p.rawValue)")
                }
            }
        }
        if q.period == .custom {
            HStack {
                DatePicker("开始日期", selection: date(\.from), displayedComponents: .date).labelsHidden().accessibilityIdentifier("bills.from")
                SubText("至")
                DatePicker("结束日期", selection: date(\.to), displayedComponents: .date).labelsHidden().accessibilityIdentifier("bills.to")
            }
        }
        HStack(spacing: 8) {
            ScopeButton(model: model, ctx: .bills)
            Button { model.dialog = .billFilter } label: {
                Text("\(Bills.filterButton(q)) ▾").font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(minHeight: 38)
                    .background(Bills.filterCount(q) > 0 ? t.lime : t.soft, in: Capsule())
            }.buttonStyle(.plain).accessibilityIdentifier("bills.filter")
            Spacer()
        }
        Card(theme: t) {
            HStack {
                ForEach(Bills.summaryText(list, state: model.state), id: \.label) { v in
                    VStack(alignment: .leading, spacing: 3) {
                        SubText(v.label, size: 11)
                        Text(v.value).font(.system(size: 17, weight: .semibold)).foregroundStyle(v.label == "收入" ? FinanceColors.income : t.ink)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.accessibilityElement(children: .combine).accessibilityIdentifier("bills.summary")
            if Bills.hasFilter(q) {
                Button("清除筛选") { model.billQuery = Bills.clearFilters(q) }.font(.system(size: 12)).accessibilityIdentifier("bills.clear")
            }
        }
        Card(theme: t) {
            if list.count == 0 { SubText("没有符合条件的账单").accessibilityIdentifier("bills.empty") }
            else { VStack(spacing: 0) { BillDaysView(days: list.days, model: model) } }
            if list.truncated { SubText("只显示前 \(Bills.limit) 笔，请缩小范围", size: 11) }
        }
    }

    func setPeriod(_ p: BillPeriod) {
        if p == .custom && model.billQuery.from == nil {
            model.billQuery.from = Periods.month(of: model.today).from; model.billQuery.to = model.today
        }
        model.billQuery.period = p
    }

    func date(_ key: WritableKeyPath<BillQuery, String?>) -> Binding<Date> {
        Binding(get: { HistoryFilterView.date(model.billQuery[keyPath: key] ?? model.today) },
                set: { model.billQuery[keyPath: key] = HealthDate.today($0) })
    }
}

/// 「🏦 全部账户 ▾」; on 统计 a full-width box with 「账户范围」.
struct ScopeButton: View {
    @ObservedObject var model: FinanceController
    let ctx: ScopeContext
    var wide = false
    @EnvironmentObject var app: AppModel
    var body: some View {
        let scope = ctx == .bills ? model.billQuery.scope : model.statsScope
        let text = "\(Scope.icon(scope, state: model.state)) \(Scope.label(scope, state: model.state))"
        Button { model.dialog = .scopePicker(ctx) } label: {
            if wide {
                HStack {
                    VStack(alignment: .leading, spacing: 2) { SubText("账户范围", size: 10); Text(text).font(.system(size: 14, weight: .semibold)) }
                    Spacer(); Text("▾")
                }.padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 50)
                    .background(app.theme.paper, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(app.theme.line))
            } else {
                Text("\(text) ▾").font(.system(size: 13, weight: .medium)).lineLimit(1).padding(.horizontal, 14).frame(minHeight: 38)
                    .background(scope == .all ? app.theme.soft : app.theme.lime, in: Capsule())
            }
        }.buttonStyle(.plain).accessibilityLabel(text).accessibilityIdentifier("\(ctx == .bills ? "bills" : "stats").scope")
    }
}

struct ScopePickerDialog: View {
    @ObservedObject var model: FinanceController
    let ctx: ScopeContext
    @EnvironmentObject var app: AppModel
    var body: some View {
        let cur = ctx == .bills ? model.billQuery.scope : model.statsScope
        DimDialog(theme: app.theme, alwaysScroll: true) {
            DialogHeader(title: "选择账户范围", close: "取消") { model.dialog = nil }
            SubText("只是筛选，不影响显示币种（右上角）。", size: 11)
            ForEach(Scope.options(state: model.state)) { o in
                ListRowButton(action: { model.setScope(o.scope, for: ctx) }) {
                    Text(o.icon).font(.system(size: 16))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(o.title).font(.system(size: 14, weight: .semibold))
                        SubText(o.subtitle, size: 11)
                    }
                    Spacer()
                    if o.scope == cur { Text("✓") }
                }.padding(.leading, o.indented ? 26 : 0).accessibilityIdentifier("scope.\(Scope.label(o.scope, state: model.state))")
            }
        }
    }
}

struct BillFilterDialog: View {
    @ObservedObject var model: FinanceController
    @State private var dir: CategoryDirection?
    @State private var names: [String] = []
    @State private var loaded = false
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        DimDialog(theme: t, alwaysScroll: true) {
            DialogHeader(title: "筛选", close: "取消") { model.dialog = nil }
            SubText("收支", size: 11)
            Segmented(theme: t, options: [(Optional<CategoryDirection>.none, "全部"), (.expense, "支出"), (.income, "收入")], selection: $dir)
                .accessibilityIdentifier("filter.dir")
            SubText("分类（可多选）", size: 11)
            WrapLayout(spacing: 6, lineSpacing: 6) {
                ForEach(Bills.filterCategories(dir, state: model.state)) { c in
                    ChipButton(label: "\(c.icon) \(c.name)", selected: names.contains(c.name), small: true) {
                        names = names.contains(c.name) ? names.filter { $0 != c.name } : names + [c.name]
                    }.accessibilityIdentifier("filter.cat.\(c.name)")
                }
            }
            HStack {
                Button("重置") { dir = nil; names = [] }.prpButton(t, .ghost).accessibilityIdentifier("filter.reset")
                Spacer()
                Button("确定") {
                    model.billQuery.direction = dir
                    model.billQuery.categoryNames = Bills.keptNames(names, direction: dir, state: model.state)
                    model.dialog = nil
                }.prpButton(t).accessibilityIdentifier("filter.ok")
            }.padding(.top, 6)
        }.onAppear {
            guard !loaded else { return }
            loaded = true; dir = model.billQuery.direction; names = model.billQuery.categoryNames
        }
    }
}

struct BillDetailDialog: View {
    @ObservedObject var model: FinanceController
    let id: String
    @State private var deleteText = "删除账单"
    @EnvironmentObject var app: AppModel
    var body: some View {
        if let e = model.state.entries.first(where: { $0.id == id }) {
            let d = Bills.detail(e, state: model.state, today: model.today)
            DimDialog(theme: app.theme) {
                HStack {
                    Text(d.title).font(.system(size: 20, weight: .semibold)).lineLimit(2)
                    Spacer()
                    Text(d.direction).font(.system(size: 11)).padding(.horizontal, 10).padding(.vertical, 4).background(app.theme.soft, in: Capsule())
                }
                Text(d.amount).font(.system(size: 28, weight: .semibold)).foregroundStyle(d.income ? FinanceColors.income : app.theme.ink)
                    .accessibilityIdentifier("billDetail.amount")
                VStack(spacing: 0) { ForEach(d.rows, id: \.label) { DetailRow(left: $0.label, right: $0.value) } }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("billDetail.rows")
                HStack {
                    Button(deleteText) { if let next = model.deleteEntry(id, confirmed: deleteText != "删除账单") { deleteText = next } }
                        .font(.system(size: 13)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("billDetail.delete")
                    Spacer()
                    Button("Done") { model.dialog = nil }.prpButton(app.theme).accessibilityIdentifier("billDetail.done")
                }.padding(.top, 8)
            }
        }
    }
}

// MARK: - 统计

struct StatsPage: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let v = Stats.view(scope: model.statsScope, period: model.statsPeriod, state: model.state, today: model.today)
        let s = model.state
        PageTitle("统计") { CurrencySwitch(model: model) }
        ScopeButton(model: model, ctx: .stats, wide: true)
        Segmented(theme: t, options: StatsPeriod.allCases.map { ($0, $0.title) }, selection: $model.statsPeriod)
        Card(theme: t) {
            HStack {
                total("支出", v.expense, v.currency)
                total("收入", v.income, v.currency, color: FinanceColors.income)
                total("结余", v.net, v.currency)
            }.accessibilityElement(children: .combine).accessibilityIdentifier("stats.totals")
            SubText(v.caption, size: 11).accessibilityIdentifier("stats.caption")
        }
        Card(theme: t) {
            SubText("近 6 个月支出")
            let mx = max(v.months.map { Dec.double($0.value) }.max() ?? 0, 1)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(v.months, id: \.label) { m in
                    VStack(spacing: 4) {
                        Text(m.highlighted ? MoneyText.number(m.value, decimals: 0) : " ").font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.6)
                        RoundedRectangle(cornerRadius: 5).fill(m.highlighted ? t.accent : t.lime)
                            .frame(height: max(2, 100 * Dec.double(m.value) / mx))
                        SubText(m.label, size: 10)
                    }.frame(maxWidth: .infinity)
                }
            }.frame(height: 140, alignment: .bottom).accessibilityElement(children: .combine).accessibilityIdentifier("stats.months")
        }
        Card(theme: t) {
            Text("支出构成").font(.system(size: 17, weight: .semibold))
            HStack(spacing: 18) {
                Donut(slices: v.donut, total: v.expense, currency: v.currency, state: s).frame(width: 130, height: 130)
                VStack(alignment: .leading, spacing: 7) {
                    if v.legend.isEmpty { SubText("这段时间没有支出") }
                    ForEach(Array(v.legend.enumerated()), id: \.offset) { i, x in
                        HStack(spacing: 6) {
                            Circle().fill(FinanceColors.slice(i, t)).frame(width: 8, height: 8)
                            Text(x.name).font(.system(size: 12)); Spacer()
                            Text(Stats.percent(x.share)).font(.system(size: 12, weight: .semibold))
                        }
                    }
                }.accessibilityElement(children: .combine).accessibilityIdentifier("stats.legend")
            }
        }
        if let title = v.accountsTitle {
            Text(title).font(.system(size: 17, weight: .semibold)).padding(.top, 6)
            Card(theme: t) {
                VStack(spacing: 0) {
                    ForEach(v.accounts, id: \.accountId) { a in
                        HStack(alignment: .top, spacing: 12) {
                            Text(a.flag).font(.system(size: 18))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(a.title).font(.system(size: 14, weight: .semibold))
                                SubText(a.subtitle, size: 11)
                                Bar(ratio: a.bar)
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 3) { Text(a.amount).font(.system(size: 14, weight: .semibold)); SubText(a.side, size: 10) }
                        }.padding(.vertical, 9).overlay(alignment: .bottom) { t.line.frame(height: 1) }
                            .accessibilityElement(children: .combine).accessibilityIdentifier("stats.account.\(a.accountId)")
                    }
                }
            }
        }
        Text("分类排行").font(.system(size: 17, weight: .semibold)).padding(.top, 6)
        Card(theme: t) {
            if v.ranking.isEmpty { SubText("暂无数据") }
            VStack(spacing: 0) {
                ForEach(v.ranking, id: \.name) { x in
                    HStack(spacing: 12) {
                        CategoryIcon(icon: x.icon)
                        VStack(alignment: .leading, spacing: 5) { Text(x.name).font(.system(size: 14, weight: .semibold)); Bar(ratio: x.bar) }
                        Spacer(minLength: 8)
                        Text(MoneyText.text(x.value, v.currency, state: s)).font(.system(size: 14, weight: .semibold))
                    }.padding(.vertical, 8).accessibilityElement(children: .combine).accessibilityIdentifier("stats.rank.\(x.name)")
                }
            }
        }
    }

    func total(_ label: String, _ v: Decimal, _ cur: String, color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            SubText(label, size: 11)
            Text(MoneyText.text(v, cur, state: model.state)).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(color ?? app.theme.ink)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Bar: View {
    let ratio: Double
    @EnvironmentObject var app: AppModel
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(app.theme.soft)
                Capsule().fill(app.theme.accent).frame(width: g.size.width * min(1, max(0, ratio)))
            }
        }.frame(height: 5)
    }
}

struct Donut: View {
    let slices: [StatsSlice]
    let total: Decimal
    let currency: String
    let state: FinanceState
    @EnvironmentObject var app: AppModel
    var body: some View {
        let all = slices.reduce(Decimal(0)) { $0 + $1.value }
        let parts = slices.map { all > 0 ? Dec.double($0.value / all) : 0 }
        ZStack {
            Circle().stroke(app.theme.soft, lineWidth: 18)
            ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                let start = parts.prefix(i).reduce(0, +)
                Circle().trim(from: start, to: start + p).stroke(FinanceColors.slice(i, app.theme), lineWidth: 18).rotationEffect(.degrees(-90))
            }
            VStack(spacing: 2) {
                SubText("总支出", size: 10)
                Text("\(state.currency(currency)?.symbol ?? "")\(MoneyText.number(total, decimals: 0))").font(.system(size: 14, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.5)
            }.padding(.horizontal, 22)
        }.padding(9).accessibilityElement(children: .ignore).accessibilityLabel("支出构成").accessibilityIdentifier("stats.donut")
    }
}

// MARK: - Export

/// Spec 导出: 选日期（本月 / 近 30 天 / 近 6 个月 / 全部 / 自定义）→ 内容 → 格式, with a preview; the file goes to the share sheet.
struct FinanceExportPage: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        if let flow = model.exportFlow {
            HStack {
                Button(flow.returnTab == "Home" ? "‹ Home" : "‹ 账户") { app.closeFinanceExport() }.font(.system(size: 13)).foregroundStyle(t.accent)
                    .accessibilityIdentifier("fexport.back")
                Spacer(); SubText("Finance · 钱袋"); Spacer()
            }
            PageTitle("Export")
            Card(theme: t) {
                Text("选择日期").font(.system(size: 17, weight: .semibold))
                SubText(flow.content.hint)
                WrapLayout {
                    ForEach(ExportPreset.allCases, id: \.self) { p in
                        ChipButton(label: p.title, selected: flow.preset == p, small: true) { model.exportFlow?.setPreset(p, today: model.today) }
                            .accessibilityIdentifier("fexport.range.\(p.rawValue)")
                    }
                    ChipButton(label: "自定义", selected: flow.preset == nil, small: true) {
                        model.exportFlow?.preset = nil
                        if model.exportFlow?.from == nil { model.exportFlow?.from = Periods.month(of: model.today).from }
                        if model.exportFlow?.to == nil { model.exportFlow?.to = model.today }
                    }.accessibilityIdentifier("fexport.range.custom")
                }
                if flow.preset == nil {
                    HStack {
                        DatePicker("From", selection: Binding(get: { HistoryFilterView.date(flow.from ?? model.today) },
                                                               set: { d in let v = HealthDate.today(d); model.exportFlow?.from = v; if let to = model.exportFlow?.to, to < v { model.exportFlow?.to = v } }),
                                   displayedComponents: .date).labelsHidden()
                        SubText("至")
                        DatePicker("To", selection: Binding(get: { HistoryFilterView.date(flow.to ?? model.today) },
                                                             set: { d in let v = HealthDate.today(d); model.exportFlow?.to = v; if let f = model.exportFlow?.from, f > v { model.exportFlow?.from = v } }),
                                   displayedComponents: .date).labelsHidden()
                    }
                }
            }
            let p = model.exportPreview(flow)
            Card(theme: t) {
                Text("内容").font(.system(size: 17, weight: .semibold))
                Segmented(theme: t, options: ExportContent.allCases.map { ($0, $0.title) },
                          selection: Binding(get: { flow.content }, set: { model.exportFlow?.content = $0 }))
                    .accessibilityIdentifier("fexport.content")
                Text("格式").font(.system(size: 17, weight: .semibold))
                Segmented(theme: t, options: ExportFormat.allCases.map { ($0, $0.title) },
                          selection: Binding(get: { flow.format }, set: { model.exportFlow?.format = $0 }))
                    .accessibilityIdentifier("fexport.format")
                Text("预览").font(.system(size: 17, weight: .semibold))
                SubText(p.note, size: 11).accessibilityIdentifier("fexport.note")
                if p.empty { SubText(p.emptyText).accessibilityIdentifier("fexport.empty") }
                else {
                    VStack(spacing: 0) { ForEach(p.rows, id: \.label) { DetailRow(left: $0.label, right: $0.value) } }
                        .accessibilityElement(children: .combine).accessibilityIdentifier("fexport.preview")
                }
            }
            let label = "↓ Export \(flow.format.rawValue.uppercased())"
            if !p.empty, let url = model.exportFile(flow) {
                ShareLink(item: url) {
                    Text(label).font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 44)
                        .background(t.accent, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(t.paper)
                }.accessibilityIdentifier("fexport.go")
            } else {
                Button(label) {}.prpButton(t, block: true).disabled(true).accessibilityIdentifier("fexport.go")
            }
        }
    }
}
