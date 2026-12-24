import SwiftUI
import FinanceModel
import FinanceDomain

// 记一笔 → 物品行 (Spec「记一笔面板 → 添加物品」): 选物品 → 填写物品 → 加到账单, and 「＋ 新物品」.
// Rules: ItemPicker / LineForm / ItemRules in FinanceDomain.

extension StockStatus {
    var label: String { switch self { case .full: "充足"; case .low: "快没了"; case .out: "没了" } }
    func color(_ t: Theme) -> Color { switch self { case .full: t.accent; case .low: HealthColors.carbBar; case .out: HealthColors.warn } }
}

/// 选物品: switch areas, pick several items (across areas), or create one.
struct ItemPickerDialog: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        DimDialog(theme: t, alwaysScroll: true) {
            DialogHeader(title: "选物品", close: "取消") { model.cancelLines() }
            SubText("可以多选，也可以切换区域继续选。")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ItemPicker.areas(state: model.state), id: \.self) { a in
                        ChipButton(label: ItemPicker.areaLabel(a, selection: model.pickSel, state: model.state), selected: a == model.pickArea) {
                            model.pickArea = a
                        }.accessibilityIdentifier("pick.area.\(a.rawValue)")
                    }
                }
            }
            VStack(spacing: 0) {
                ForEach(ItemPicker.items(in: model.pickArea, state: model.state)) { it in
                    let on = model.pickSel.contains(it.id)
                    ListRowButton(action: { model.pickSel = ItemPicker.toggle(it.id, model.pickSel) }) {
                        Text(on ? "✓" : (it.kind == .qty ? "⚖️" : "🏷️")).font(.system(size: 15, weight: .semibold)).frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.name).font(.system(size: 14, weight: .semibold))
                            SubText(ItemPicker.hint(it), size: 11)
                        }
                        Spacer()
                    }
                    .background(on ? t.lime.opacity(0.55) : .clear)
                    .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("pick.item.\(it.name)")
                }
            }
            Button("＋ 新物品") { model.dialog = .itemForm(model.pickArea) }
                .prpButton(t, .ghost, block: true).accessibilityIdentifier("pick.newItem")
            Button(ItemPicker.fillText(model.pickSel)) { model.fillLines() }
                .prpButton(t, block: true).disabled(model.pickSel.isEmpty).accessibilityIdentifier("pick.fill")
        }
    }
}

/// 填写物品: one card per item (按用量: 数量 + 金额; 按产品: 规格 + 状态 + 金额), 来源, more specs of one product.
struct LineFormDialog: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var cur: String { model.record?.currency ?? model.display }

    var body: some View {
        DimDialog(theme: t, alwaysScroll: true) {
            HStack {
                Text("填写物品").font(.system(size: 20, weight: .semibold)); Spacer()
                Button("‹ 选物品") { model.dialog = .itemPicker }.font(.system(size: 13)).accessibilityIdentifier("lf.back")
            }
            SubText("金额选填；跨区域时每一行都要填。总金额会自动补到不少于物品合计。", size: 11)
            ForEach(Array(model.lineCards.enumerated()), id: \.offset) { i, c in
                if let it = model.state.item(c.itemId) { card(i, c, it) }
            }
            HStack {
                Button("取消") { model.cancelLines() }.prpButton(t, .ghost)
                Spacer()
                Button(LineForm.submitText(model.lineCards)) { model.addLinesToRecord() }.prpButton(t).accessibilityIdentifier("lf.add")
            }.padding(.top, 4)
        }
    }

    func bind(_ i: Int, _ kp: WritableKeyPath<LineCard, String>) -> Binding<String> {
        Binding(get: { model.lineCards.indices.contains(i) ? model.lineCards[i][keyPath: kp] : "" },
                set: { if model.lineCards.indices.contains(i) { model.lineCards[i][keyPath: kp] = $0 } })
    }

    func field(_ placeholder: String, _ text: Binding<String>, id: String, label: String, number: Bool = false) -> some View {
        TextField(placeholder, text: text).keyboardType(number ? .decimalPad : .default).font(.system(size: 13))
            .padding(.horizontal, 10).frame(minHeight: 38)
            .background(t.paper, in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).stroke(t.line))
            .accessibilityLabel(label).accessibilityIdentifier(id)
    }

    @ViewBuilder func card(_ i: Int, _ c: LineCard, _ it: StockItem) -> some View {
        let another = LineForm.isAnotherSpec(i, model.lineCards)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(it.name).font(.system(size: 14, weight: .semibold))
                if another { SubText("· 另一个规格", size: 11) }
                Spacer()
                Text(model.state.areaName(it.area)).font(.system(size: 10)).padding(.horizontal, 8).padding(.vertical, 3).background(t.soft, in: Capsule())
                if another {
                    Button { model.lineCards = LineForm.remove(at: i, model.lineCards) } label: { Text("×").frame(width: 28, height: 28) }
                        .foregroundStyle(HealthColors.warn).accessibilityLabel("删除这个规格").accessibilityIdentifier("lf.remove.\(i)")
                }
            }
            if it.kind == .qty {
                HStack(spacing: 8) {
                    field(it.unit == .piece ? "个数，如 10" : "重量 g，如 1000", bind(i, \.qty), id: "lf.qty.\(i)", label: "\(it.name) 数量", number: true)
                    field("金额 \(cur)", bind(i, \.amount), id: "lf.amount.\(i)", label: "\(it.name) 金额", number: true)
                }
            } else {
                productFields(i, c, it)
            }
            field("来源（选填），如 FairPrice", bind(i, \.note), id: "lf.note.\(i)", label: "\(it.name) 来源")
            if it.kind == .product {
                Button("＋ 同一产品的另一个规格") { model.lineCards = LineForm.addSpec(after: i, model.lineCards) }
                    .font(.system(size: 12)).accessibilityIdentifier("lf.more.\(i)")
            }
        }
        .padding(14).background(t.background, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain).accessibilityIdentifier("lf.card.\(i)")
    }

    @ViewBuilder func productFields(_ i: Int, _ c: LineCard, _ it: StockItem) -> some View {
        let known = LineForm.knownSpecs(it.id, state: model.state)
        let picked = LineForm.known(c, state: model.state)
        if !known.isEmpty {
            WrapLayout(spacing: 6, lineSpacing: 6) {
                ForEach(known, id: \.spec) { k in
                    ChipButton(label: k.spec, selected: picked?.spec == k.spec, small: true) {
                        if model.lineCards.indices.contains(i) { model.lineCards[i] = LineForm.pickSpec(k.spec, model.lineCards[i]) }
                    }.accessibilityIdentifier("lf.known.\(i).\(k.spec)")
                }
            }
        }
        field(known.isEmpty ? "规格，如 Skippy 颗粒 340g" : "或填新规格", bind(i, \.spec), id: "lf.spec.\(i)", label: "\(it.name) 规格")
        if let picked {
            if let line = LineForm.specLine(picked.info) { SubText(line, size: 10) }
        } else {
            HStack(spacing: 6) {
                field("品牌（选填）", bind(i, \.brand), id: "lf.brand.\(i)", label: "品牌")
                field("净含量", bind(i, \.size), id: "lf.size.\(i)", label: "净含量", number: true).frame(width: 76)
                ForEach(SizeUnit.allCases, id: \.self) { u in
                    ChipButton(label: u.rawValue, selected: c.sizeUnit == u, small: true) {
                        if model.lineCards.indices.contains(i) { model.lineCards[i].sizeUnit = u }
                    }.accessibilityIdentifier("lf.unit.\(i).\(u.rawValue)")
                }
            }
            field("规格备注（选填），如 颗粒款", bind(i, \.specNote), id: "lf.specnote.\(i)", label: "规格备注")
        }
        HStack(spacing: 6) {
            ForEach(StockStatus.allCases, id: \.self) { st in
                let on = c.status == st
                Button { if model.lineCards.indices.contains(i) { model.lineCards[i].status = st } } label: {
                    Text(st.label).font(.system(size: 12, weight: on ? .semibold : .regular)).frame(maxWidth: .infinity, minHeight: 34)
                        .background(on ? st.color(t) : t.paper, in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(on ? .clear : t.line))
                        .foregroundStyle(on ? t.paper : t.ink)
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("lf.status.\(i).\(st.rawValue)")
            }
        }
        field("金额 \(cur)", bind(i, \.amount), id: "lf.amount.\(i)", label: "\(it.name) 金额", number: true)
    }
}

/// 添加物品 from 选物品 (the same fields as 物品设置). Saved items are picked right away.
struct ItemFormDialog: View {
    @ObservedObject var model: FinanceController
    @State private var draft: ItemDraft
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    /// nil = new item; `fromPicker` = 「＋ 新物品」 inside 选物品 (back to the picker), else 家当.
    let itemId: String?
    let fromPicker: Bool
    @State private var deleteText = "删除物品"

    init(model: FinanceController, area: AreaId, itemId: String? = nil, fromPicker: Bool = true) {
        self.model = model
        self.itemId = itemId
        self.fromPicker = fromPicker
        let it = itemId.flatMap { model.state.item($0) }
        _draft = State(initialValue: it.map { ItemRules.draft(for: $0, state: model.state) } ?? ItemDraft(area: area))
    }

    var body: some View {
        DimDialog(theme: t, alwaysScroll: true) {
            DialogHeader(title: itemId == nil ? "添加物品" : "物品设置", close: "取消") { model.dialog = fromPicker ? .itemPicker : nil }
            FieldBox(label: "名称", text: $draft.name, placeholder: "例如：鸡蛋、花生酱", id: "if.name")
            SubText("区域", size: 11)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(StockAreas.visible(model.state)) { a in
                        ChipButton(label: a.name, selected: draft.area == a.id, small: true) { draft.area = a.id }.accessibilityIdentifier("if.area.\(a.id.rawValue)")
                    }
                }
            }
            SubText("记录方式", size: 11)
            Segmented(theme: t, options: [(StockKind.qty, "按用量（重量 / 个数）"), (.product, "按产品（规格 + 状态）")], selection: $draft.kind)
            if draft.kind == .qty {
                SubText("单位", size: 11)
                Segmented(theme: t, options: [(StockUnit.g, "克（单价 / 斤）"), (.piece, "个（单价 / 个）")], selection: $draft.unit)
                SubText("怎么扣", size: 11)
                Segmented(theme: t, options: [(DeductBy.meal, "餐食扣 + 可手动"), (.manual, "只手动扣")], selection: $draft.deductBy)
                FieldBox(label: "低于多少提醒补货（\(draft.unit.rawValue)）", text: $draft.lowAt, keyboard: .decimalPad, placeholder: "不设", id: "if.low")
                if itemId == nil {
                    FieldBox(label: "现在大约有（\(draft.unit.rawValue)）", text: $draft.current, keyboard: .decimalPad, placeholder: "0", id: "if.now")
                }
            }
            HStack {
                SubText("链接 Health 食材（选填）", size: 11)
                Spacer()
                Picker("链接 Health 食材", selection: Binding(get: { draft.ingredientId ?? "" }, set: { draft.ingredientId = $0.isEmpty ? nil : $0 })) {
                    Text("不链接").tag("")
                    ForEach(ItemRules.ingredientChoices(model.ingredients(), itemId: itemId, state: model.state)) { c in
                        Text(c.label).tag(c.id)
                    }
                }.pickerStyle(.menu).accessibilityIdentifier("if.ingredient")
            }
            SubText("按用量：链接后才能用餐食扣。按产品：链接后结算时会问状态。", size: 10)
            Toggle("缺货时在区域首页提示补货", isOn: $draft.showRestock).font(.system(size: 13)).accessibilityIdentifier("if.restock")
            HStack {
                if let id = itemId {
                    Button(deleteText) { if let next = model.deleteItem(id, confirmed: deleteText != "删除物品") { deleteText = next } }
                        .font(.system(size: 13)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("if.delete")
                }
                Spacer()
                Button("保存") {
                    if let id = itemId { model.saveItemSettings(id, draft) }
                    else if fromPicker { model.addItem(draft) } else { model.addStockItem(draft) }
                }.prpButton(t).accessibilityIdentifier("if.save")
            }.padding(.top, 6)
        }
    }
}
