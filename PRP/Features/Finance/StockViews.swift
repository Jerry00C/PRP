import SwiftUI
import FinanceModel
import FinanceDomain
import HealthDomain

// 家当 (Spec 家当): 首页 → 区域页 → 物品详情, and 结算. No bottom bar; 「‹ 家当」「‹ 冰箱」 go back.

struct StockRoot: View {
    @ObservedObject var model: FinanceController
    var body: some View {
        switch model.stockScreen {
        case .home: StockHomePage(model: model)
        case .area(let a): StockAreaPage(model: model, area: a)
        case .item(let id): StockItemPage(model: model, itemId: id)
        case .settle: SettlePage(model: model)
        }
    }
}

struct BackLink: View {
    let label: String
    let id: String
    let action: () -> Void
    @EnvironmentObject var app: AppModel
    var body: some View {
        Button("‹ \(label)", action: action).font(.system(size: 13)).foregroundStyle(app.theme.accent).frame(minHeight: 36)
            .accessibilityIdentifier(id)
    }
}

struct StockHomePage: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let st = Settle.status(state: model.state, today: model.today)
        PageTitle("家当") {
            Button("区域 ⚙") { model.areasOpen = true }.font(.system(size: 13)).foregroundStyle(t.accent).accessibilityIdentifier("stock.areas")
        }
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                SubText(st.text, size: 12).accessibilityIdentifier("stock.lastCutoff")
            }
            Spacer()
            Button(st.button) { model.openSettle() }.prpButton(t, st.enabled ? .primary : .ghost, small: true).disabled(!st.enabled)
                .accessibilityIdentifier("stock.settle")
        }.padding(16).background(t.paper, in: RoundedRectangle(cornerRadius: 18))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            // mock v6: every visible area (6 built-in + own), then 「＋ 新区域」
            ForEach(StockAreas.visible(model.state)) { a in
                let tile = StockPages.areaTile(a.id, state: model.state)
                Button { model.openArea(a.id) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: a.icon).font(.system(size: 22))
                        Text(a.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        SubText("\(tile?.count ?? 0) 种", size: 10)
                        if let n = tile?.restock, n > 0 {
                            Text("补货 \(n)").font(.system(size: 10, weight: .medium)).padding(.horizontal, 7).padding(.vertical, 2)
                                .background(HealthColors.warn.opacity(0.15), in: Capsule()).foregroundStyle(HealthColors.warn)
                        }
                    }.frame(maxWidth: .infinity, minHeight: 112).background(t.paper, in: RoundedRectangle(cornerRadius: 16))
                }.buttonStyle(.plain).accessibilityIdentifier("stock.area.\(a.id.rawValue)")
            }
            if model.state.stockAreas.count < StockAreas.maxAreas {
                Button { model.areaForm = AreaDraft(name: "", icon: "shippingbox") } label: {
                    VStack(spacing: 6) {
                        Text("＋").font(.system(size: 22, weight: .light))
                        Text("新区域").font(.system(size: 14, weight: .semibold))
                    }.frame(maxWidth: .infinity, minHeight: 112).foregroundStyle(t.accent)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(t.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5])))
                }.buttonStyle(.plain).accessibilityIdentifier("stock.newArea")
            }
        }
        Button("＋ 添加物品") { model.dialog = .stockItemForm(nil) }.prpButton(t, .ghost, block: true).accessibilityIdentifier("stock.addItem")
    }
}

struct StockAreaPage: View {
    @ObservedObject var model: FinanceController
    let area: AreaId
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let s = model.state
        let need = Restock.list(area: area, state: s)
        let counts = StockPages.counts(area, state: s)
        BackLink(label: "家当", id: "stock.back") { model.openStock(.home) }
        PageTitle(s.areaName(area)) {
            Button("编辑") {
                if let a = s.stockArea(area) { model.areaForm = AreaDraft(id: a.id, name: a.name, icon: a.icon) }
            }.font(.system(size: 13)).foregroundStyle(t.accent).accessibilityIdentifier("stock.editArea")
        }
        SubText(StockPages.areaNote(state: s), size: 11)
        Card(theme: t) {
            if need.isEmpty { SubText("没有需要补货的东西 ✓").accessibilityIdentifier("restock.none") }
            else {
                HStack { Text("该补货").font(.system(size: 17, weight: .semibold)); Spacer(); SubText("\(need.count) 种") }
                VStack(spacing: 0) {
                    ForEach(need, id: \.item.id) { r in
                        ListRowButton(action: { model.openStock(.item(r.item.id)) }) {
                            Text(r.item.name).font(.system(size: 13)); Spacer()
                            Text(r.note).font(.system(size: 12)).foregroundStyle(HealthColors.warn)
                        }.accessibilityIdentifier("restock.\(r.item.name)")
                    }
                }
            }
        }
        Segmented(theme: t, options: [(StockKind.qty, "按用量 · \(counts[.qty] ?? 0)"), (.product, "按产品 · \(counts[.product] ?? 0)")],
                  selection: $model.stockTab)
        let tiles = StockPages.tiles(area, kind: model.stockTab, state: s)
        if tiles.isEmpty { SubText("还没有。在家当主页面「＋ 添加物品」") }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(tiles) { tile in ItemTileView(tile: tile) { model.openStock(.item(tile.itemId)) } }
        }
    }
}

struct ItemTileView: View {
    let tile: ItemTile
    let action: () -> Void
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Text(tile.name).font(.system(size: 14, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if tile.restock {
                        Text("补货").font(.system(size: 10, weight: .medium)).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(HealthColors.warn, in: Capsule()).foregroundStyle(.white)
                    }
                }
                SubText(tile.meta, size: 10)
                if !tile.unit.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(tile.value).font(.system(size: 24, weight: .semibold))
                        Text(tile.unit).font(.system(size: 12))
                    }.foregroundStyle(tile.restock ? HealthColors.warn : t.ink)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(t.soft)
                            Capsule().fill(tile.restock ? HealthColors.warn : t.accent).frame(width: g.size.width * tile.fill)
                            if let m = tile.lowMark {
                                Rectangle().fill(t.ink.opacity(0.5)).frame(width: 2, height: 10).offset(x: g.size.width * m - 1)
                            }
                        }
                    }.frame(height: 6)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(tile.statusCounts, id: \.0) { st, n in
                            HStack(spacing: 5) { Circle().fill(st.color(t)).frame(width: 7, height: 7); Text("\(st.title) \(n)").font(.system(size: 12)) }
                        }
                    }
                }
                SubText(tile.foot, size: 10)
            }.padding(13).frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
                .background(t.paper, in: RoundedRectangle(cornerRadius: 16)).shadow(color: .black.opacity(0.06), radius: 8, y: 3)
        }.buttonStyle(.plain).accessibilityIdentifier("tile.item.\(tile.name)")
    }
}

struct StockItemPage: View {
    @ObservedObject var model: FinanceController
    let itemId: String
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let s = model.state
        if let it = s.item(itemId) {
            BackLink(label: model.state.areaName(it.area), id: "stock.back") { model.openArea(it.area, tab: it.kind) }
            PageTitle(it.name)
            WrapLayout(spacing: 6, lineSpacing: 6) {
                ForEach(ItemPages.tags(itemId, state: s, ingredientName: model.ingredientName, batches: model.healthFeed().batches), id: \.self) { tag in
                    Text(tag).font(.system(size: 11)).padding(.horizontal, 10).padding(.vertical, 4).background(t.soft, in: Capsule())
                }
            }.accessibilityElement(children: .combine).accessibilityIdentifier("item.tags")
            if it.kind == .qty { qty(it) } else { product(it) }
            Text("最近变动").font(.system(size: 17, weight: .semibold)).padding(.top, 6)
            Card(theme: t) {
                let logs = ItemPages.recentLogs(itemId, state: s)
                if logs.isEmpty { SubText("还没有") }
                VStack(spacing: 0) { ForEach(Array(logs.enumerated()), id: \.offset) { _, l in DetailRow(left: l.label, right: l.value) } }
                    .accessibilityElement(children: .combine).accessibilityIdentifier("item.logs")
            }
            Button("设置") { model.dialog = .stockItemForm(itemId) }.prpButton(t, .ghost, block: true).accessibilityIdentifier("item.settings")
        }
    }

    @ViewBuilder func qty(_ it: StockItem) -> some View {
        let need = Restock.note(it, specs: model.state.specs) != nil
        Card(theme: t) {
            SubText("现在大约")
            Text(Restock.amountText(it.current ?? 0, unit: it.unit)).font(.system(size: 32, weight: .semibold))
                .foregroundStyle(need ? HealthColors.warn : t.ink).accessibilityIdentifier("item.current")
            SubText(ItemPages.qtyNote(it), size: 11)
            HStack(spacing: 8) {
                Button("− 手动扣") { model.dialog = .adjust(it.id, add: false) }.prpButton(t, .light, block: true).accessibilityIdentifier("item.minus")
                Button("＋ 手动加") { model.dialog = .adjust(it.id, add: true) }.prpButton(t, .light, block: true).accessibilityIdentifier("item.plus")
            }
        }
        HStack { Text("买过的价格").font(.system(size: 17, weight: .semibold)); Spacer(); SubText("单价自动算", size: 11) }.padding(.top, 6)
        Card(theme: t) {
            let buys = ItemPages.purchases(it.id, state: model.state)
            if buys.isEmpty { SubText("记账时选这个物品，这里就会出现") }
            VStack(spacing: 0) {
                ForEach(Array(buys.enumerated()), id: \.offset) { _, b in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) { Text(b.title).font(.system(size: 13)); SubText(b.detail, size: 11) }
                        Spacer()
                        Text(b.price).font(.system(size: 13, weight: .semibold))
                    }.padding(.vertical, 8).overlay(alignment: .bottom) { t.line.frame(height: 1) }
                }
            }.accessibilityElement(children: .combine).accessibilityIdentifier("item.buys")
        }
    }

    @ViewBuilder func product(_ it: StockItem) -> some View {
        HStack {
            Text("规格").font(.system(size: 17, weight: .semibold)); Spacer()
            Button("＋ 规格") { model.dialog = .addSpec(it.id) }.font(.system(size: 13)).accessibilityIdentifier("item.addSpec")
        }
        let cards = ItemPages.specCards(it.id, state: model.state)
        if cards.isEmpty { Card(theme: t) { SubText("还没有规格。记账时填，或点「＋ 规格」。") } }
        ForEach(cards) { c in
            Card(theme: t) {
                HStack { Text(c.spec).font(.system(size: 15, weight: .semibold)); Spacer(); SubText(c.countText, size: 11) }
                if let line = c.line { SubText(line, size: 11) }
                StatusButtons(selected: c.status, id: "spec.\(c.spec)") { model.setSpecStatus(c.id, $0) }
                ForEach(Array(c.buys.enumerated()), id: \.offset) { _, b in
                    HStack(alignment: .top) {
                        Text(b.title).font(.system(size: 12)); Spacer()
                        VStack(alignment: .trailing, spacing: 2) { Text(b.detail).font(.system(size: 12, weight: .semibold)); if !b.price.isEmpty { SubText(b.price, size: 10) } }
                    }
                }
            }
        }
        SubText("首页按产品名提示：没有一个规格是「充足」就算该补货。填了净含量的规格会算每 100 g / 100 ml / 个 的单价，方便比较。", size: 10)
    }
}

/// 充足 / 快没了 / 没了.
struct StatusButtons: View {
    let selected: StockStatus?
    let id: String
    let tap: (StockStatus) -> Void
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack(spacing: 6) {
            ForEach(StockStatus.allCases, id: \.self) { st in
                Button { tap(st) } label: {
                    Text(st.title).font(.system(size: 12)).frame(maxWidth: .infinity, minHeight: 32)
                        .background(selected == st ? st.color(app.theme) : app.theme.soft, in: RoundedRectangle(cornerRadius: 9))
                        .foregroundStyle(selected == st ? Color.white : app.theme.ink)
                }.buttonStyle(.plain).accessibilityAddTraits(selected == st ? .isSelected : []).accessibilityIdentifier("\(id).\(st.rawValue)")
            }
        }
    }
}

// MARK: - 结算

struct SettlePage: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        BackLink(label: "家当 · 取消结算", id: "settle.cancel") { model.cancelSettle() }
        PageTitle("结算")
        if let w = model.settleWindow, let cut = model.settleCutoff {
            Card(theme: t) {
                HStack {
                    SubText("结算到（最晚昨天）")
                    Spacer()
                    DatePicker("结算到", selection: Binding(get: { HistoryFilterView.date(cut) }, set: { model.setCutoff(HealthDate.today($0)) }),
                               in: HistoryFilterView.date(w.from)...HistoryFilterView.date(w.latest), displayedComponents: .date)
                        .labelsHidden().accessibilityIdentifier("settle.cutoff")
                }
                SubText(Settle.rangeText(from: w.from, cutoff: cut), size: 11).accessibilityIdentifier("settle.range")
            }
            if model.settleRows.isEmpty {
                Card(theme: t) { SubText("这段时间没有可导入的记录。也可以直接确认，把结算日往前推。").accessibilityIdentifier("settle.empty") }
            }
            ForEach(SettleGroup.allCases, id: \.self) { g in
                let idx = model.settleRows.indices.filter { model.settleRows[$0].group == g }
                if !idx.isEmpty {
                    HStack { Text(g.title).font(.system(size: 17, weight: .semibold)); Spacer(); SubText("\(idx.count) 条") }.padding(.top, 6)
                    SubText(g.subtitle, size: 10)
                    Card(theme: t) {
                        VStack(spacing: 0) { ForEach(idx, id: \.self) { i in SettleRowView(model: model, index: i) } }
                    }
                }
            }
            Button(Settle.confirmText(model.settleRows)) { model.confirmSettle() }.prpButton(t, block: true).accessibilityIdentifier("settle.confirm")
        }
    }
}

struct SettleRowView: View {
    @ObservedObject var model: FinanceController
    let index: Int
    @State private var text = ""
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        // Rows are cleared on 确认 / 取消 before the page goes away.
        if model.settleRows.indices.contains(index) { row(model.settleRows[index]) }
    }

    @ViewBuilder func row(_ r: SettleRow) -> some View {
        let it = model.state.item(r.itemId)
        let name = (it?.name ?? "已删除") + (r.spec.map { " · \($0)" } ?? "")
        HStack(alignment: .center, spacing: 10) {
            Button { if model.settleRows.indices.contains(index) { model.settleRows[index].on.toggle() } } label: {
                Image(systemName: r.on ? "checkmark.square.fill" : "square").font(.system(size: 20)).foregroundStyle(t.accent)
            }.buttonStyle(.plain).accessibilityLabel("包含这一条").accessibilityAddTraits(r.on ? .isSelected : [])
                .accessibilityIdentifier("settle.on.\(name)")
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 13, weight: .semibold))
                SubText(r.source + (r.delta != nil ? " · 现在 \(Restock.amountText(it?.current ?? 0, unit: it?.unit))" : ""), size: 10)
                if r.delta == nil {
                    StatusButtons(selected: r.status, id: "settle.st.\(name)") { st in
                        if model.settleRows.indices.contains(index) { model.settleRows[index].status = st }
                    }
                }
            }
            if r.delta != nil {
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    TextField("0", text: $text).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).frame(width: 70)
                        .padding(.horizontal, 6).frame(minHeight: 32).background(t.paper, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(t.line))
                        .accessibilityLabel("数量").accessibilityIdentifier("settle.qty.\(name)")
                        .onChange(of: text) { v in
                            if let d = Double(v.trimmingCharacters(in: .whitespaces)), model.settleRows.indices.contains(index) { model.settleRows[index].delta = d }
                        }
                    SubText(it?.unit?.rawValue ?? "", size: 11)
                }
            }
        }.padding(.vertical, 9).opacity(r.on ? 1 : 0.45).overlay(alignment: .bottom) { t.line.frame(height: 1) }
            .onAppear { text = NumberText.plain(r.delta ?? 0) }
    }
}

// MARK: - Dialogs

struct AdjustDialog: View {
    @ObservedObject var model: FinanceController
    let itemId: String
    let add: Bool
    @State private var amount = ""
    @State private var note = ""
    @EnvironmentObject var app: AppModel
    var body: some View {
        let it = model.state.item(itemId)
        DimDialog(theme: app.theme, alwaysScroll: true) {
            DialogHeader(title: "\(add ? "手动加" : "手动扣") · \(it?.name ?? "")", close: "取消") { model.dialog = nil }
            FieldBox(label: it?.unit == .piece ? "个数" : "克数", text: $amount, keyboard: .decimalPad, id: "adj.amount")
            FieldBox(label: "备注（选填）", text: $note, placeholder: add ? "例如：别人送的" : "例如：吃完了、过期扔了", id: "adj.note")
            HStack {
                if !add { Button("全部用完") { model.useAll(itemId) }.font(.system(size: 13)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("adj.all") }
                Spacer()
                Button("保存") { model.adjust(itemId, add: add, amount: amount, note: note) }.prpButton(app.theme).accessibilityIdentifier("adj.save")
            }.padding(.top, 6)
        }
    }
}

struct AddSpecDialog: View {
    @ObservedObject var model: FinanceController
    let itemId: String
    @State private var name = ""
    @State private var brand = ""
    @State private var size = ""
    @State private var unit = SizeUnit.g
    @State private var note = ""
    @EnvironmentObject var app: AppModel
    var body: some View {
        DimDialog(theme: app.theme, alwaysScroll: true) {
            DialogHeader(title: "添加规格", close: "取消") { model.dialog = nil }
            FieldBox(label: "名称", text: $name, placeholder: "例如：Skippy 颗粒 340g", id: "spec.name")
            HStack(spacing: 8) {
                FieldBox(label: "品牌（选填）", text: $brand, id: "spec.brand")
                FieldBox(label: "净含量", text: $size, keyboard: .decimalPad, id: "spec.size")
            }
            Segmented(theme: app.theme, options: SizeUnit.allCases.map { ($0, $0.rawValue) }, selection: $unit)
            FieldBox(label: "备注（选填）", text: $note, id: "spec.note")
            HStack { Spacer()
                Button("添加") { model.addSpec(itemId, name: name, brand: brand, size: size, unit: unit, note: note) }.prpButton(app.theme)
                    .accessibilityIdentifier("spec.save")
            }.padding(.top, 6)
        }
    }
}

/// 区域 ⚙ (mock v6): drag ≡ to reorder, the switch shows / hides, 「编辑」, 「＋ 新区域」.
struct StockAreasPage: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        VStack(spacing: 0) {
            HStack {
                Button("‹ 家当") { model.areasOpen = false }.font(.system(size: 14)).foregroundStyle(t.accent).accessibilityIdentifier("areas.back")
                Spacer(); Text("区域").font(.system(size: 15, weight: .semibold)); Spacer()
                Button("＋ 新区域") { model.areaForm = AreaDraft(name: "", icon: "shippingbox") }.prpButton(t, .light, small: true)
                    .disabled(model.state.stockAreas.count >= StockAreas.maxAreas).accessibilityIdentifier("areas.new")
            }.padding(.horizontal, 20).padding(.vertical, 12)
            List {
                Section {
                    ForEach(model.state.stockAreas) { a in
                        HStack(spacing: 12) {
                            Image(systemName: a.icon).font(.system(size: 16)).frame(width: 26)
                            Text(a.name).font(.system(size: 15))
                            Spacer()
                            SubText("\(StockPages.areaTile(a.id, state: model.state)?.count ?? 0) 种", size: 11)
                            Button("编辑") { model.areaForm = AreaDraft(id: a.id, name: a.name, icon: a.icon) }.font(.system(size: 13))
                                .foregroundStyle(t.accent).buttonStyle(.borderless).accessibilityIdentifier("areas.edit.\(a.id.rawValue)")
                            Toggle("显示", isOn: Binding(get: { !a.hidden }, set: { model.setAreaHidden(a.id, !$0) })).labelsHidden().tint(t.accent)
                                .accessibilityIdentifier("areas.show.\(a.id.rawValue)")
                        }
                    }.onMove { model.moveAreas(from: $0, to: $1) }
                } footer: {
                    Text("开关 = 在家当首页、首页 Finance 块和「记一笔」里显示。有物品的区域不能隐藏。最多 \(StockAreas.maxAreas) 个区域。").font(.system(size: 11))
                }.listRowBackground(t.paper)
            }
            .listStyle(.insetGrouped).scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
        }
        .background(t.background.ignoresSafeArea())
        .overlay { if let d = model.areaForm { AreaFormDialog(model: model, draft: d) } }
        .overlay(alignment: .bottom) { if let toast = model.toast { ToastView(text: toast).padding(.bottom, 40).allowsHitTesting(false) } }
    }
}

/// 「新区域 / 编辑区域」: a name (1–6) and one of 18 icons; own areas can be deleted when empty (two taps).
struct AreaFormDialog: View {
    @ObservedObject var model: FinanceController
    @State var draft: AreaDraft
    @State private var armed = false
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        DimDialog(theme: t, alwaysScroll: true) {
            Text(draft.id == nil ? "新区域" : "编辑区域").font(.system(size: 20, weight: .semibold))
            FieldBox(label: "名字", text: $draft.name, placeholder: "例如：阳台", id: "areaForm.name")
            SubText("图标", size: 11)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                ForEach(StockAreas.icons, id: \.symbol) { i in
                    Button { draft.icon = i.symbol } label: {
                        Image(systemName: i.symbol).font(.system(size: 17)).frame(maxWidth: .infinity, minHeight: 44)
                            .background(draft.icon == i.symbol ? t.accent : t.soft, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(draft.icon == i.symbol ? t.paper : t.ink)
                    }.accessibilityLabel(i.name).accessibilityIdentifier("areaForm.icon.\(i.symbol)")
                        .accessibilityAddTraits(draft.icon == i.symbol ? .isSelected : [])
                }
            }
            HStack {
                if let id = draft.id, model.state.stockArea(id)?.builtIn == false {
                    Button(armed ? "确认删除？" : "删除区域") { if armed { model.deleteArea(id) } else { armed = true } }
                        .font(.system(size: 14)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("areaForm.delete")
                }
                Spacer()
                Button("取消") { model.areaForm = nil }.prpButton(t, .ghost)
                Button("保存") { model.saveArea(draft) }.prpButton(t).accessibilityIdentifier("areaForm.save")
            }.padding(.top, 6)
        }
    }
}
