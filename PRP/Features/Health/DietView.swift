import SwiftUI
import HealthModel
import HealthDomain

/// Diet page (Spec「Diet 与 macro 目标」, mock diet / prep): Meals = week strip, intake vs target, one card per shown 餐次;
/// The meals only (the Prep page was removed, mock v7 §8). Rules come from `DietRules`.
struct DietView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: HealthController
    var t: Theme { app.theme }

    var body: some View {
        // mock v7 §8: no Prep page any more — Diet is the meals only.
        TabPage {
            PageTitle("Diet") {
                if model.dietPage?.hasPlan == true {
                    Button { model.mealTypesOpen = true } label: { HStack(spacing: 4) { Text("餐次"); Image(systemName: "gearshape") } }
                        .prpButton(t, .ghost, small: true).accessibilityIdentifier("diet.mealTypes")
                }
            }
            meals
        }
    }

    @ViewBuilder var meals: some View {
        if let b = model.dietPage { meals(b) } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
    }

    @ViewBuilder func meals(_ b: DietPage) -> some View {
        if !b.hasPlan {
            Card(theme: t) {
                Text("暂无饮食计划").font(.system(size: 17, weight: .semibold))
                SubText("在 Mine → 目标 设定每日 macro；每天吃什么由导入的餐食记录决定。")
                HStack {
                    Button("设定目标") { app.selectTab("Mine") }.prpButton(t, .light)
                    Button("Import ↑") { app.openImport() }.prpButton(t, .ghost)
                }
            }
        } else {
            WeekNav(start: model.dietWeek, showsRange: model.dietDate == model.today,
                    prev: { model.shiftDietWeek(-7) }, next: { model.shiftDietWeek(7) }, toToday: { model.dietBackToToday() })
            // mock v7 §6: this week — save it (from its Sunday on) or fill it from a saved week
            HStack(spacing: 8) {
                if b.canSaveWeek {
                    Button("保存这一周") { model.openWeekSave(model.dietWeek) }.prpButton(t, .ghost, small: true).accessibilityIdentifier("diet.saveWeek")
                }
                if !model.state.weekTemplates.isEmpty {
                    Menu {
                        ForEach(model.state.weekTemplates) { w in Button(w.name) { model.askApply(.week(w.id, model.dietWeek)) } }
                    } label: { Text("用保存的一周 ›").font(.system(size: 12, weight: .medium)).foregroundStyle(t.accent) }.accessibilityIdentifier("diet.useWeek")
                }
                Spacer()
            }
            HStack(spacing: 7) {
                ForEach(b.cells) { cell in
                    DayCellView(cell: cell) { model.selectDiet(cell.date) }
                }
            }
            IntakeCardView(card: b.intake)
            // 这一天的计划 (mock v3 §3): edit every meal at once, or clear the day's unlogged meals.
            HStack(spacing: 8) {
                Text("这一天的计划").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("编辑整天 ↗") { model.openDayPlan() }.prpButton(t, .light, small: true).accessibilityIdentifier("diet.dayPlan")
                if model.dietDate <= model.today {
                    Button("保存…") { model.openDaySave(model.dietDate) }.prpButton(t, small: true).accessibilityIdentifier("diet.save")
                }
                if b.clearText != nil {
                    Button("清空") { model.clearDayAsk = model.dietDate }.prpButton(t, .ghost, small: true)
                        .foregroundStyle(HealthColors.warn).accessibilityIdentifier("diet.clearDay")
                }
            }
            ForEach(b.cards) { MealCardView(card: $0, model: model) }
            SubText("肉类按生重、米和燕麦按干重 · 仅 Log 后计入摄入", size: 10).frame(maxWidth: .infinity)
        }
    }
}

struct IntakeCardView: View {
    let card: IntakeCard
    @EnvironmentObject var app: AppModel
    var body: some View {
        Card(theme: app.theme) {
            HStack { SubText(card.label); Spacer(); SubText(card.dateText) }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(card.kcal).font(.system(size: 34, weight: .semibold)).accessibilityIdentifier("diet.intake")
                SubText(card.target, size: 13).accessibilityIdentifier("diet.target")
            }
            HStack(alignment: .top, spacing: 15) {
                ForEach([("Protein", card.protein), ("Carbs", card.carb), ("Fat", card.fat)], id: \.0) { name, v in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.system(size: 10)).foregroundStyle(app.theme.muted)
                        Text(v).font(.system(size: 19, weight: .medium))
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

struct MealCardView: View {
    let card: MealCard
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    var body: some View {
        switch card.kind {
        case .none, .skipped:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.name).font(.system(size: 15, weight: .semibold))
                    SubText(card.subtitle ?? "", size: 12)
                }
                Spacer()
                Button(card.kind == .none ? "＋ 安排" : "恢复") {
                    card.kind == .none ? model.arrange(card.session) : model.toggleSkip(card.id)
                }.prpButton(t, .ghost, small: true).accessibilityLabel(card.kind == .none ? "安排 \(card.name)" : "恢复 \(card.name)")
                    .accessibilityIdentifier("meal.\(card.kind == .none ? "arrange" : "restore").\(card.session.rawValue)")
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(t.line, style: StrokeStyle(lineWidth: 1, dash: [5])))
        case .meal:
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.name).font(.system(size: 17, weight: .semibold))
                        if let n = card.note { SubText(n, size: 12) }
                    }
                    Spacer()
                    StatusPill(text: card.status, style: card.logged ? .done : .planned).accessibilityIdentifier("meal.status.\(card.session.rawValue)")
                    if card.canSkip {
                        Button("不吃") { model.toggleSkip(card.id) }.font(.system(size: 12)).accessibilityLabel("不吃\(card.name)")
                            .accessibilityIdentifier("meal.skip.\(card.session.rawValue)")
                    }
                    Button("Edit ↗") { model.editMeal(card.id) }.font(.system(size: 12)).accessibilityLabel("编辑\(card.name)")
                        .accessibilityIdentifier("meal.edit.\(card.session.rawValue)")
                    if !card.logged {
                        ConfirmLink(label: "删除", confirm: "确认删除") { model.deleteMeal(card.id) }
                            .accessibilityIdentifier("meal.delete.\(card.session.rawValue)")
                    }
                }
                if let e = card.empty { SubText(e, size: 12) }
                VStack(spacing: 4) {
                    ForEach(Array(card.rows.enumerated()), id: \.offset) { _, r in
                        HStack {
                            Text(r.name).font(.system(size: 13))
                            Spacer()
                            Text(r.qty).font(.system(size: 13, weight: .medium))
                            if !r.unit.isEmpty { Text(r.unit).font(.system(size: 10)).foregroundStyle(t.muted) }
                        }.foregroundStyle(r.supplement ? t.muted : t.ink)
                    }
                }
                if card.dirty { SubText("有未应用草稿", size: 11) }
                HStack(alignment: .firstTextBaseline) {
                    Text(card.kcal).font(.system(size: 20, weight: .semibold)).accessibilityIdentifier("meal.kcal.\(card.session.rawValue)")
                    SubText("kcal", size: 11)
                    SubText(card.pcf, size: 11)
                    Spacer()
                    Button(card.button) { card.logged ? model.undoMeal(card.id) : model.logMeal(card.id) }
                        .prpButton(t, card.logged ? .ghost : .light, small: true).accessibilityIdentifier("meal.log.\(card.session.rawValue)")
                }.padding(.top, 8).overlay(alignment: .top) { t.line.frame(height: 1) }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(card.logged ? t.soft : t.paper, in: RoundedRectangle(cornerRadius: 20))
        }
    }
}

/// Edit: add / remove ingredients, change quantities (empty = 适量). Mock drawEditor.
struct MealEditorDialog: View {
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    var body: some View {
        if let e = model.mealEditor, let m = model.state.meals.first(where: { $0.id == e.mealId }) {
            DimDialog(theme: t, alwaysScroll: true) {
                HStack { Text(model.state.mealName(m.mealSession)).font(.system(size: 20, weight: .semibold)); Spacer()
                    StatusPill(text: "Draft", style: .planned) }
                ForEach(Array(e.rows.enumerated()), id: \.offset) { j, r in
                    let g = model.state.ingredient(r.ingredientId)
                    HStack(spacing: 8) {
                        Text(g?.name ?? r.ingredientId).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
                        TextField("适量", text: Binding(get: { model.mealEditor?.rows[safe: j]?.text ?? "" },
                                                       set: { v in if model.mealEditor?.rows.indices.contains(j) == true { model.mealEditor?.rows[j].text = v } }))
                            .keyboardType(.decimalPad).frame(width: 70).padding(.horizontal, 8).frame(minHeight: 36)
                            .background(t.paper, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(t.line))
                            .accessibilityLabel("\(g?.name ?? "")数量").accessibilityIdentifier("editor.qty.\(j)")
                        Text(g.map { DietFormat.unit($0.unit.kind) } ?? "").font(.system(size: 11)).foregroundStyle(t.muted).frame(width: 38, alignment: .leading)
                        Button("×") { model.mealEditor?.rows.remove(at: j) }.foregroundStyle(HealthColors.warn).accessibilityLabel("删除食材")
                    }
                }
                Menu {
                    ForEach(model.pickerGroups, id: \.title) { group in
                        if !group.items.isEmpty {
                            Section(group.title) {
                                ForEach(group.items, id: \.id) { g in
                                    Button(g.name) {
                                        model.mealEditor?.rows.append(MealEditor.Row(ingredientId: g.id, text: NumberText.plain(DietRules.defaultQty(g))))
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    Text("＋ 添加食材").font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, minHeight: 38)
                        .background(t.soft, in: RoundedRectangle(cornerRadius: 10))
                }.accessibilityIdentifier("editor.add")
                if !model.state.mealTemplates.isEmpty {                      // mock v7 §6: 用保存的单餐
                    Menu {
                        ForEach(model.state.mealTemplates) { mt in Button(mt.name) { model.askApply(.meal(mt.id, m.date, m.mealSession)) } }
                    } label: { Text("用保存的单餐 ›").font(.system(size: 12, weight: .medium)).foregroundStyle(t.accent) }.accessibilityIdentifier("editor.useMeal")
                }
                if let items = e.items {
                    RemoteCompute(model, "v1/health/macro", ItemsInput(items: items), as: Macro.self) { total in
                        SubText(total.map { "\(DietFormat.kcal($0.kcal)) kcal" } ?? "…").accessibilityIdentifier("editor.total")
                    }
                } else { SubText("—").accessibilityIdentifier("editor.total") }
                HStack(spacing: 8) {
                    Button("Cancel") { model.mealEditor = nil }.prpButton(t, .ghost)
                    Spacer()
                    Button("Save draft") { model.saveMeal(e, log: false) }.prpButton(t, .ghost).accessibilityIdentifier("editor.save")
                    Button(m.isLogged ? "Update log" : "Log") { model.saveMeal(e, log: true) }.prpButton(t).accessibilityIdentifier("editor.log")
                }.padding(.top, 6)
                if m.isLogged { SubText("Save draft 保留实际记录；Update log 更新摄入。", size: 10) }
            }
        }
    }
}

