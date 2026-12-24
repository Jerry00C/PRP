import SwiftUI
import FinanceModel
import FinanceDomain
import HealthDomain

// Finance · 钱袋 (Spec「钱袋」). Rules come from FinanceDomain; these views only lay them out.

/// The area's icon (SF Symbol); mock v6: areas can have another icon or be the user's own.
func areaSymbol(_ a: AreaId, _ state: FinanceState) -> String { state.stockArea(a)?.icon ?? "shippingbox" }

func decimalValue(_ s: String) -> Decimal? {
    let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "，", with: ".")
    return t.isEmpty ? nil : Decimal(string: t)
}

/// Home: Finance across the whole row — 钱袋 (this month, count, Export) | 家当 (six area icons).
struct FinanceBlock: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let m = model.monthSummary
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("≋").font(.system(size: 25))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Finance").font(.system(size: 18, weight: .medium))
                    Text("钱袋 · 家当").font(.system(size: 10)).foregroundStyle(t.lime)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    Button { app.selectTab("fin.home") } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Image(systemName: "dollarsign.circle").font(.system(size: 20))
                            Text("钱袋").font(.system(size: 16, weight: .medium))
                            Text("记账 · 预算 · 账户").font(.system(size: 10)).opacity(0.75)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.accessibilityIdentifier("tile.wallet")
                    HStack { Text("本月 \(model.money(m.spent, decimals: 0))"); Spacer(); Text("\(m.count) 笔") }
                        .font(.system(size: 10)).foregroundStyle(t.lime).accessibilityIdentifier("wallet.stats")
                    Button { app.openFinanceExport(from: "Home") } label: {
                        HStack(spacing: 4) { Image(systemName: "square.and.arrow.up"); Text("Export") }.font(.system(size: 12))
                            .frame(maxWidth: .infinity, minHeight: 30).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    }.accessibilityLabel("钱袋 Export").accessibilityIdentifier("wallet.export")
                }.padding(12).frame(maxWidth: .infinity).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 8) {
                    Button { model.openStock(.home); app.selectTab(FinanceRoute.stock) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Image(systemName: "archivebox").font(.system(size: 20))
                            Text("家当").font(.system(size: 16, weight: .medium))
                            Text("\(StockAreas.visible(model.state).count) 个区域 · 食材与日用").font(.system(size: 10)).opacity(0.75)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.accessibilityIdentifier("tile.stock")
                    // the visible areas (at most 8 icons; more → 「+N」)
                    let areas = StockAreas.visible(model.state)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                        ForEach(areas.prefix(areas.count > 8 ? 7 : 8)) { a in
                            Image(systemName: a.icon).font(.system(size: 13)).frame(maxWidth: .infinity, minHeight: 24).accessibilityLabel(a.name)
                        }
                        if areas.count > 8 { Text("+\(areas.count - 7)").font(.system(size: 11)).frame(maxWidth: .infinity, minHeight: 24) }
                    }
                }.padding(12).frame(maxWidth: .infinity).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(t.accent, in: RoundedRectangle(cornerRadius: 22)).foregroundStyle(t.paper)
    }
}

/// 钱袋 bottom bar: 首页 · 统计 · ＋ · 账单 · 账户 (the round ＋ opens 记一笔).
struct WalletNav: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        HStack(alignment: .center) {
            item("fin.home", "house", "首页")
            item("fin.stats", "chart.pie", "统计")
            Button { model.openRecord() } label: {
                Text("＋").font(.system(size: 26, weight: .medium)).frame(width: 54, height: 54).background(t.accent, in: Circle()).foregroundStyle(t.paper)
            }.frame(maxWidth: .infinity).accessibilityLabel("记一笔").accessibilityIdentifier("wallet.add")
            item("fin.bills", "list.bullet", "账单")
            item("fin.accounts", "creditcard", "账户")
        }.padding(.horizontal, 15).padding(.vertical, 8).overlay(alignment: .top) { t.line.frame(height: 1) }
    }
    func item(_ tab: String, _ icon: String, _ name: String) -> some View {
        Button { app.selectTab(tab) } label: {
            VStack(spacing: 5) { Image(systemName: icon).font(.title3); Text(name).font(.caption) }
                .frame(maxWidth: .infinity, minHeight: 50).background(app.tab == tab ? t.lime : .clear, in: RoundedRectangle(cornerRadius: 13))
        }.foregroundStyle(app.tab == tab ? t.ink : t.muted).accessibilityIdentifier("wtab.\(tab)")
    }
}

/// Top-right display-currency switch (flag + code).
struct CurrencySwitch: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var body: some View {
        Button { model.dialog = .displayCurrency } label: {
            Text("\(CurrencyRules.flag(model.display)) \(model.display) ▾").font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 10).frame(minHeight: 32).background(app.theme.soft, in: Capsule())
        }.buttonStyle(.plain).accessibilityLabel("显示币种").accessibilityIdentifier("wallet.currency")
    }
}

/// 钱袋首页: the month card with budget bars, then the 分类预算 / 最近账单 tabs.
struct WalletHomePage: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let s = model.state, today = model.today, d = model.display
        let month = Periods.month(of: today), week = Periods.week(of: today)
        let out = Budgets.spent(state: s, in: month)
        let inc = s.entries.filter { $0.direction == .income && month.contains($0.date) }.reduce(Decimal(0)) { $0 + Rates.displayValue($1, state: s) }
        let total = Budgets.weeklyTotal(state: s)
        PageTitle("\(Int(today.dropFirst(5).prefix(2)) ?? 0) 月账本") { CurrencySwitch(model: model) }
        VStack(alignment: .leading, spacing: 12) {
            Text("本月支出 · 折合 \(d)").font(.system(size: 12)).foregroundStyle(t.lime)
            Text(model.money(out)).font(.system(size: 34, weight: .semibold)).accessibilityIdentifier("wallet.monthSpent")
            HStack {
                VStack(alignment: .leading) { Text("本月收入").font(.system(size: 10)).foregroundStyle(t.lime); Text(model.money(inc, decimals: 0)) }
                Spacer()
                VStack(alignment: .leading) { Text("结余").font(.system(size: 10)).foregroundStyle(t.lime); Text(model.money(inc - out, decimals: 0)) }
                Spacer()
            }.font(.system(size: 14, weight: .medium))
            if total > 0 {
                BudgetBar(label: "本周预算", spent: Budgets.spent(state: s, in: week), budget: total, model: model)
                BudgetBar(label: "本月预算（自动）", spent: out, budget: Budgets.monthly(weekly: total, month: today), model: model)
                if let note = Budgets.unbudgetedNote(state: s, today: today) {
                    Button(note) { model.dialog = .budget }.font(.system(size: 11)).foregroundStyle(t.lime)
                }
            } else {
                Button("＋ 按分类设置每周预算") { model.dialog = .budget }.font(.system(size: 13)).foregroundStyle(t.lime)
                    .accessibilityIdentifier("wallet.setBudget")
            }
        }.padding(21).frame(maxWidth: .infinity, alignment: .leading).background(t.ink, in: RoundedRectangle(cornerRadius: 20)).foregroundStyle(t.paper)
        WalletHomeTabs(model: model)
    }
}

struct BudgetBar: View {
    let label: String
    let spent: Decimal
    let budget: Decimal
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var body: some View {
        let level = Budgets.level(spent: spent, budget: budget)
        let color: Color = level == .over ? Color(red: 0xe3 / 255, green: 0x9a / 255, blue: 0x7b / 255)
            : level == .warning ? Color(red: 0xd6 / 255, green: 0xad / 255, blue: 0x55 / 255) : app.theme.lime
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("\(label) \(model.money(budget, decimals: 0))")
                Spacer()
                Text(Budgets.leftText(spent: spent, budget: budget, currency: model.display, state: model.state))
            }.font(.system(size: 11))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule().fill(color).frame(width: g.size.width * min(1, budget > 0 ? Dec.double(spent / budget) : 0))
                }
            }.frame(height: 6)
        }
    }
}

// MARK: - 账户

struct AccountsPage: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        PageTitle("账户") { CurrencySwitch(model: model) }
        Segmented(theme: t, options: AccountsTab.allCases.map { ($0, $0.rawValue) }, selection: $model.accountsTab)
        switch model.accountsTab {
        case .net: netWorth
        case .accounts: accounts
        case .settings: settings
        }
    }

    @ViewBuilder var netWorth: some View {
        let n = AccountRules.netWorth(state: model.state)
        Card(theme: t) {
            SubText("净资产 · 折合 \(model.display)")
            Text(model.money(n.total)).font(.system(size: 32, weight: .semibold)).accessibilityIdentifier("net.total")
            if let debt = n.overdraft {
                HStack {
                    VStack(alignment: .leading) { SubText("资产", size: 11); Text(model.money(n.assets, decimals: 0)).font(.system(size: 15, weight: .semibold)) }
                    Spacer()
                    VStack(alignment: .leading) { SubText("透支", size: 11); Text(model.money(debt, decimals: 0)).font(.system(size: 15, weight: .semibold)).foregroundStyle(HealthColors.warn) }
                    Spacer()
                }.accessibilityIdentifier("net.overdraft")
            }
            if !n.distribution.isEmpty {
                SubText("资产分布", size: 11)
                GeometryReader { g in
                    HStack(spacing: 0) {
                        ForEach(Array(n.distribution.enumerated()), id: \.offset) { i, p in
                            Rectangle().fill(shade(i)).frame(width: g.size.width * p.share)
                        }
                    }
                }.frame(height: 10).clipShape(Capsule())
                WrapLayout(spacing: 10, lineSpacing: 4) {
                    ForEach(Array(n.distribution.enumerated()), id: \.offset) { i, p in
                        HStack(spacing: 4) { Circle().fill(shade(i)).frame(width: 7, height: 7); SubText("\(p.title) \(Int((p.share * 100).rounded()))%", size: 11) }
                    }
                }
            }
        }
        if !n.perCard.isEmpty {
            Card(theme: t) {
                ForEach(Array(n.perCard.enumerated()), id: \.offset) { _, p in DetailRow(left: p.title, right: model.money(p.total, decimals: 0)) }
            }
        } else {
            Card(theme: t) {
                SubText("还没有账户。")
                Button("＋ 添加账户（银行卡 / 现金）") { model.dialog = .accountForm(nil) }.prpButton(t, .light).accessibilityIdentifier("acc.addEmpty")
            }
        }
    }

    func shade(_ i: Int) -> Color {
        [t.accent, Color(red: 0x6f / 255, green: 0x8f / 255, blue: 0x7c / 255), Color(red: 0xa7 / 255, green: 0xbb / 255, blue: 0xa9 / 255),
         Color(red: 0xd6 / 255, green: 0xad / 255, blue: 0x55 / 255), Color(red: 0xe6 / 255, green: 0xc9 / 255, blue: 0x8a / 255)][i % 5]
    }

    @ViewBuilder var accounts: some View {
        HStack { Text("我的账户").font(.system(size: 17, weight: .semibold)); Spacer()
            Button("＋ 添加") { model.dialog = .accountForm(nil) }.font(.system(size: 13)).accessibilityIdentifier("acc.add") }
        ForEach(AccountRules.groups(state: model.state), id: \.title) { g in
            HStack { SubText(g.title, size: 12); Spacer(); SubText("≈ \(model.money(g.total))", size: 12) }.padding(.top, 4)
            ForEach(g.cards) { c in AccountCardView(card: c, model: model) }
        }
        Button("＋ 添加账户（银行卡 / 现金）") { model.dialog = .accountForm(nil) }.prpButton(t, .ghost, block: true)
    }

    @ViewBuilder var settings: some View {
        let s = model.state
        Card(theme: t) {
            row("显示币种", "\(CurrencyRules.flag(model.display)) \(model.display)", "set.currency") { model.dialog = .displayCurrency }
            row("分类", CategoryRules.summary(state: s), "set.categories") { model.dialog = .categories }
            row("币种与汇率", CurrencyRules.summary(state: s), "set.rates") { model.dialog = .rates }
            row("预算", BudgetRules.summary(state: s), "set.budget") { model.dialog = .budget }
            row("导出", "账单明细 / 分类报表", "set.export") { app.openFinanceExport(from: "fin.accounts") }
        }
    }

    func row(_ a: String, _ b: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        ListRowButton(action: action) {
            Text(a).font(.system(size: 14, weight: .semibold)); Spacer(); SubText("\(b) ›", size: 12)
        }.accessibilityIdentifier(id)
    }
}

struct AccountCardView: View {
    let card: AccountCard
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var body: some View {
        Button { model.dialog = .accountDetail(card.id) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Text(AccountRules.typeIcon(card.type)).font(.system(size: 20))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.institution).font(.system(size: 15, weight: .semibold))
                        SubText(card.name ?? AccountRules.typeName(card.type), size: 11)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        SubText(card.single ? "余额" : "合计折合", size: 10)
                        Text((card.single ? "" : "≈ ") + model.money(card.total)).font(.system(size: 15, weight: .semibold))
                    }
                }
                ForEach(card.accounts) { a in
                    let b = card.balances[a.id] ?? 0
                    HStack {
                        Text("\(CurrencyRules.flag(a.currency)) \(a.currency)").font(.system(size: 11, weight: .medium)).padding(.horizontal, 7).padding(.vertical, 3)
                            .background(app.theme.soft, in: Capsule())
                        SubText("\(model.state.currency(a.currency)?.name ?? a.currency)账户", size: 11)
                        Spacer()
                        Text(model.money(b, a.currency)).font(.system(size: 13, weight: .medium)).foregroundStyle(b < 0 ? HealthColors.warn : app.theme.ink)
                    }
                }
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(app.theme.paper, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityIdentifier("acc.card.\(card.institution)")
    }
}

// MARK: - Dialogs

struct FinanceDialogHost: View {
    @ObservedObject var model: FinanceController
    let dialog: FinanceDialog
    @EnvironmentObject var app: AppModel
    var body: some View {
        switch dialog {
        case .displayCurrency: DisplayCurrencyDialog(model: model)
        case .categories: CategoriesDialog(model: model)
        case .rates: RatesDialog(model: model)
        case .budget: BudgetDialog(model: model)
        case .accountForm(let id): AccountFormDialog(model: model, cardId: id).id(id ?? "new")
        case .accountDetail(let id): AccountDetailDialog(model: model, cardId: id)
        case .accountPicker: AccountPickerDialog(model: model)
        case .datePicker: RecordDateDialog(model: model)
        case .overBudget(let o): OverBudgetDialog(model: model, info: o)
        case .notice(let title, let message): NoticeDialog(model: model, title: title, message: message)
        case .itemPicker: ItemPickerDialog(model: model)
        case .lineForm: LineFormDialog(model: model)
        case .itemForm(let area): ItemFormDialog(model: model, area: area)
        case .scopePicker(let ctx): ScopePickerDialog(model: model, ctx: ctx)
        case .billFilter: BillFilterDialog(model: model)
        case .billDetail(let id): BillDetailDialog(model: model, id: id).id(id)
        case .stockItemForm(let id):
            ItemFormDialog(model: model, area: id.flatMap { model.state.item($0)?.area } ?? .fridge, itemId: id, fromPicker: false).id(id ?? "new")
        case .adjust(let id, let add): AdjustDialog(model: model, itemId: id, add: add).id("\(id)\(add)")
        case .addSpec(let id): AddSpecDialog(model: model, itemId: id)
        }
    }
}

struct DialogHeader: View {
    let title: String
    let close: String
    let action: () -> Void
    var body: some View {
        HStack { Text(title).font(.system(size: 20, weight: .semibold)); Spacer(); Button(close, action: action).font(.system(size: 13)) }
    }
}

struct DisplayCurrencyDialog: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var body: some View {
        DimDialog(theme: app.theme, alwaysScroll: true) {
            DialogHeader(title: "显示币种", close: "关闭") { model.dialog = nil }
            SubText("首页、账户合计和「全部账户」统计会按这个币种折算显示")
            ForEach(CurrencyRules.choices(state: model.state)) { c in
                ListRowButton(action: { model.setDisplay(c.code) }) {
                    Text(CurrencyRules.flag(c.code))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(c.code) · \(c.name)").font(.system(size: 14, weight: .semibold))
                        SubText(c.code == "CNY" ? "基准币种" : "1 \(c.code) = \(c.rateToBase) CNY", size: 11)
                    }
                    Spacer()
                    if c.code == model.display { Text("✓") }
                }.accessibilityIdentifier("cur.\(c.code)")
            }
        }
    }
}

struct CategoriesDialog: View {
    @ObservedObject var model: FinanceController
    @State private var dir = CategoryDirection.expense
    @State private var icon = "🏷️"
    @State private var name = ""
    @State private var confirming: [String: String] = [:]
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        DimDialog(theme: t, alwaysScroll: true) {
            DialogHeader(title: "分类", close: "完成") { model.dialog = nil }
            Segmented(theme: t, options: [(CategoryDirection.expense, "支出"), (.income, "收入")], selection: $dir)
            HStack(spacing: 8) {
                TextField("图标", text: $icon).frame(width: 48).multilineTextAlignment(.center).padding(.vertical, 8)
                    .background(t.paper, in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).stroke(t.line))
                    .accessibilityLabel("图标")
                TextField("新分类，例如：宠物", text: $name).padding(8).background(t.paper, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(t.line)).accessibilityIdentifier("cat.newName")
                Button("添加") { if model.addCategory(name, icon: icon, direction: dir) { name = ""; icon = "🏷️" } }
                    .prpButton(t, small: true).accessibilityIdentifier("cat.add")
            }
            ForEach(CategoryRules.active(dir, state: model.state)) { c in
                HStack {
                    Text("\(c.icon) \(c.name)").font(.system(size: 14))
                    SubText("· \(CategoryRules.usage(c.id, state: model.state)) 笔", size: 11)
                    Spacer()
                    Button(confirming[c.id] ?? "删除") {
                        if let next = model.deleteCategory(c.id, confirmed: confirming[c.id] != nil) { confirming[c.id] = next }
                        else { confirming[c.id] = nil }
                    }.font(.system(size: 12)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("cat.delete.\(c.name)")
                }.padding(.vertical, 6).overlay(alignment: .bottom) { t.line.frame(height: 1) }
            }
            SubText("删除分类不影响已有账单，它们保留原来的分类名。", size: 10)
        }
    }
}

struct RatesDialog: View {
    @ObservedObject var model: FinanceController
    @State private var rates: [String: String] = [:]
    @State private var code = ""
    @State private var name = ""
    @State private var symbol = ""
    @State private var rate = ""
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let list = CurrencyRules.choices(state: model.state).filter { $0.code != "CNY" }
        DimDialog(theme: t, alwaysScroll: true) {
            DialogHeader(title: "币种与汇率", close: "取消") { model.dialog = nil }
            SubText("汇率手动更新，不联网。基准币种 CNY。改汇率只影响之后记的账，以及折合显示和预算、统计。", size: 11)
            ForEach(list) { c in
                HStack(alignment: .bottom) {
                    FieldBox(label: "\(CurrencyRules.flag(c.code)) 1 \(c.code)（\(c.name)）= ? CNY",
                             text: Binding(get: { rates[c.code] ?? "\(c.rateToBase)" }, set: { rates[c.code] = $0 }),
                             keyboard: .decimalPad, id: "rate.\(c.code)")
                    if CurrencyRules.canDelete(c.code, state: model.state) {
                        Button("删除") { model.deleteCurrency(c.code) }.font(.system(size: 12)).foregroundStyle(HealthColors.warn)
                            .padding(.bottom, 10).accessibilityIdentifier("rate.delete.\(c.code)")
                    }
                }
            }
            HStack { Spacer()
                Button("保存汇率") {
                    var r: [String: Decimal?] = [:]
                    for c in list { r[c.code] = decimalValue(rates[c.code] ?? "\(c.rateToBase)") }
                    if model.saveRates(r) { model.dialog = nil }
                }.prpButton(t).accessibilityIdentifier("rates.save")
            }
            Text("添加币种").font(.system(size: 16, weight: .semibold)).padding(.top, 8)
            SubText("先填汇率才能添加；添加后账户和记账里才能用这个币种。", size: 11)
            HStack(spacing: 8) {
                FieldBox(label: "代码", text: $code, placeholder: "如 JPY", id: "nc.code")
                FieldBox(label: "名称", text: $name, placeholder: "如 日元", id: "nc.name")
            }
            HStack(spacing: 8) {
                FieldBox(label: "符号", text: $symbol, placeholder: "如 ¥", id: "nc.symbol")
                FieldBox(label: "汇率", text: $rate, keyboard: .decimalPad, placeholder: "1 单位 = ? CNY", id: "nc.rate")
            }
            Button("＋ 添加币种") {
                if model.addCurrency(code: code, name: name, symbol: symbol, rate: decimalValue(rate)) { code = ""; name = ""; symbol = ""; rate = "" }
            }.prpButton(t, .light, block: true).accessibilityIdentifier("nc.add")
        }
    }
}

struct BudgetDialog: View {
    @ObservedObject var model: FinanceController
    @State private var values: [String: String] = [:]
    @State private var loaded = false
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var parsed: [String: Decimal?] {
        Dictionary(uniqueKeysWithValues: CategoryRules.active(.expense, state: model.state).map { ($0.id, decimalValue(values[$0.id] ?? "")) })
    }
    var body: some View {
        let p = BudgetRules.preview(parsed, state: model.state, today: model.today)
        DimDialog(theme: t, alwaysScroll: true) {
            DialogHeader(title: "预算", close: "取消") { model.dialog = nil }
            SubText("按支出分类设每周预算（周一到周日），留空表示不设。总预算 = 各分类之和；月预算自动生成：每周 ÷ 7 × 当月天数。金额按 \(model.display)。", size: 11)
            ForEach(CategoryRules.active(.expense, state: model.state)) { c in
                HStack {
                    Text(c.icon); Text(c.name).font(.system(size: 14)); Spacer()
                    TextField("不设", text: Binding(get: { values[c.id] ?? "" }, set: { values[c.id] = $0 })).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).frame(width: 96).padding(.horizontal, 8).frame(minHeight: 34)
                        .background(t.paper, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(t.line))
                        .accessibilityLabel("\(c.name) 每周预算").accessibilityIdentifier("bud.\(c.id)")
                }
            }
            HStack { Text("每周总预算").font(.system(size: 14, weight: .semibold)); Spacer(); Text(p.weekly).font(.system(size: 14, weight: .semibold)) }
                .accessibilityIdentifier("bud.weekly")
            HStack { SubText("本月（自动）"); Spacer(); SubText(p.monthly) }
            HStack { Spacer()
                Button("取消") { model.dialog = nil }.prpButton(t, .ghost)
                Button("保存") { if model.saveBudget(parsed) { model.dialog = nil } }.prpButton(t).accessibilityIdentifier("bud.save")
            }
        }.onAppear {
            guard !loaded else { return }
            loaded = true
            for c in CategoryRules.active(.expense, state: model.state) {
                if let v = Budgets.weekly(c.id, state: model.state) { values[c.id] = MoneyText.number(v).replacingOccurrences(of: ",", with: "") }
            }
        }
    }
}

struct AccountFormDialog: View {
    @ObservedObject var model: FinanceController
    let cardId: String?
    @State private var draft = AccountDraft(type: .bank, institution: "", openingDate: "")
    @State private var amounts: [String: String] = [:]
    @State private var selected: Set<String> = []
    @State private var date = Date()
    @State private var loaded = false
    @State private var deleteText = "删除账户"
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    var card: AccountCard? { cardId.flatMap { id in AccountRules.cards(state: model.state).first { $0.id == id } } }

    var body: some View {
        DimDialog(theme: t, alwaysScroll: true) {
            DialogHeader(title: cardId == nil ? "添加账户" : "编辑账户", close: "取消") { model.dialog = nil }
            SubText("账户类型", size: 11)
            HStack(spacing: 6) {
                ForEach(AccountRules.typeChoices, id: \.self) { ty in
                    ChipButton(label: "\(AccountRules.typeIcon(ty)) \(AccountRules.typeName(ty))", selected: draft.type == ty, small: true) { draft.type = ty }
                        .accessibilityIdentifier("acc.type.\(ty.rawValue)")
                }
            }
            FieldBox(label: "名称", text: $draft.institution, placeholder: "例如：华侨银行 OCBC、家里现金", id: "acc.name")
            FieldBox(label: "备注（选填）", text: $draft.name, placeholder: "例如：储蓄卡、工资卡", id: "acc.note")
            HStack { SubText("开始日期", size: 11); Spacer(); DatePicker("开始日期", selection: $date, displayedComponents: .date).labelsHidden() }
            SubText("币种账户（可多选）· 填初始余额", size: 11)
            ForEach(CurrencyRules.choices(state: model.state)) { c in
                HStack {
                    Button {
                        if selected.contains(c.code) { selected.remove(c.code) } else { selected.insert(c.code) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: selected.contains(c.code) ? "checkmark.square.fill" : "square").foregroundStyle(t.accent)
                            Text("\(CurrencyRules.flag(c.code)) \(c.code) · \(c.name)").font(.system(size: 13))
                        }
                    }.buttonStyle(.plain).accessibilityIdentifier("acc.cur.\(c.code)")
                    Spacer()
                    TextField("0.00", text: Binding(get: { amounts[c.code] ?? "" }, set: { amounts[c.code] = $0 })).keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.trailing).frame(width: 110).padding(.horizontal, 8).frame(minHeight: 34)
                        .background(t.paper, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(t.line))
                        .accessibilityLabel("\(c.code) 金额").accessibilityIdentifier("acc.amount.\(c.code)")
                }
            }
            HStack {
                if let card {
                    Button(deleteText) { if let next = model.deleteAccount(card.accounts.map(\.id), confirmed: deleteText != "删除账户") { deleteText = next } }
                        .font(.system(size: 13)).foregroundStyle(HealthColors.warn)
                }
                Spacer()
                Button("保存") {
                    var d = draft
                    d.openingDate = HealthDate.today(date)
                    d.balances = [:]
                    for code in selected { d.balances[code] = .some(decimalValue(amounts[code] ?? "")) }
                    if model.saveAccount(d) { model.dialog = nil }
                }.prpButton(t).accessibilityIdentifier("acc.save")
            }.padding(.top, 8)
        }.onAppear {
            guard !loaded else { return }
            loaded = true
            date = HistoryFilterView.date(model.today)          // the app's today (fixed in UI tests)
            if let card {
                draft = AccountDraft(card: card, state: model.state)
                selected = Set(card.accounts.map(\.currency))
                for a in card.accounts { amounts[a.currency] = MoneyText.number(a.openingBalance).replacingOccurrences(of: ",", with: "") }
                date = HistoryFilterView.date(draft.openingDate)
            }
        }
    }
}

struct AccountDetailDialog: View {
    @ObservedObject var model: FinanceController
    let cardId: String
    @EnvironmentObject var app: AppModel
    var body: some View {
        if let card = AccountRules.cards(state: model.state).first(where: { $0.id == cardId }) {
            DimDialog(theme: app.theme, alwaysScroll: true) {
                DialogHeader(title: "\(AccountRules.typeIcon(card.type)) \(card.institution)", close: "关闭") { model.dialog = nil }
                SubText("\(card.name ?? AccountRules.typeName(card.type)) · 合计折合 \(model.display)")
                Text(model.money(card.total)).font(.system(size: 26, weight: .semibold))
                ForEach(card.accounts) { a in
                    VStack(alignment: .leading, spacing: 0) {
                        DetailRow(left: "\(CurrencyRules.flag(a.currency)) \(a.currency) · 开始于 \(HealthDate.short(a.openingDate))",
                                  right: model.money(card.balances[a.id] ?? 0, a.currency))
                        SubText(Bills.monthFlow(a.id, state: model.state, today: model.today), size: 10).padding(.top, 3)
                    }
                }
                Text("最近账单").font(.system(size: 15, weight: .semibold)).padding(.top, 6)
                let recent = Bills.recent(scope: .card(card.id), state: model.state, limit: 12)
                if recent.isEmpty { SubText("还没有账单", size: 12) }
                VStack(spacing: 0) {
                    ForEach(recent) { e in
                        BillRowView(row: Bills.row(e, state: model.state, today: model.today, showAccount: false)) { model.dialog = .billDetail(e.id) }
                    }
                }
                HStack(spacing: 8) {
                    Spacer()
                    Button("编辑") { model.dialog = .accountForm(card.id) }.prpButton(app.theme, .ghost).accessibilityIdentifier("acc.edit")
                    Button("看分析") { model.analyse(card: card.id); app.selectTab("fin.stats") }.prpButton(app.theme, .ghost).accessibilityIdentifier("acc.stats")
                    Button("记一笔") { model.dialog = nil; model.openRecord(account: card.accounts.first?.id) }.prpButton(app.theme).accessibilityIdentifier("acc.record")
                }
            }
        }
    }
}
