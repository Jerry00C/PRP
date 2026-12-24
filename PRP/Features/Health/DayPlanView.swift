import SwiftUI
import HealthModel
import HealthDomain

/// 「编辑整天」 (docs/mocks/PRP_UI_Mock_v3_Edit.html §3): every meal of the day on one page. Logged meals are read only;
/// an emptied meal is deleted on Save; quantities left empty mean 适量.
struct DayPlanPage: View {
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    var body: some View {
        if let d = model.dayPlan {
            VStack(spacing: 0) {
                HStack {
                    Button("取消") { model.dayPlan = nil }.font(.system(size: 14)).accessibilityIdentifier("dayPlan.cancel")
                    Spacer()
                    Text("\(HealthDate.short(d.date)) \(HealthDate.weekdayName(d.date)) · 整天计划").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button("保存") { model.saveDayPlan() }.prpButton(t, small: true).accessibilityIdentifier("dayPlan.save")
                }.padding(.horizontal, 20).padding(.vertical, 12)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        RemoteCompute(model, "v1/health/days/\(d.date)/plan/summary", d, as: DayPlanSummary.self) { sum in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("计划合计 / 当日目标").font(.system(size: 12)).foregroundStyle(t.lime)
                                Spacer()
                                Button("改当天目标 ›") { model.mineDialog = .dayGoal(d.date) }.font(.system(size: 12)).foregroundStyle(t.lime)
                                    .accessibilityIdentifier("dayPlan.target")
                            }
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(sum?.kcal ?? "…").font(.system(size: 26, weight: .semibold)).accessibilityIdentifier("dayPlan.kcal")
                                Text(sum?.target ?? "").font(.system(size: 12)).foregroundStyle(t.lime)
                            }
                            Text(sum?.pcf ?? "").font(.system(size: 11)).foregroundStyle(t.lime)
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            .background(t.ink, in: RoundedRectangle(cornerRadius: 18)).foregroundStyle(t.paper)
                        }
                        // mock v7 §6: 用保存的一天 — the whole day is replaced (asked first)
                        if !model.state.dayTemplates.isEmpty {
                            SubText("用保存的一天", size: 11)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(model.state.dayTemplates) { dt in
                                        RemoteCompute(model, "v1/health/macro", ItemsInput(items: dt.meals.flatMap(\.items)), as: Macro.self) { mac in
                                            DietTemplateCard(name: dt.name, kcal: Int((mac?.kcal ?? 0).rounded()), macro: mac ?? .zero,
                                                             sub: "\(dt.meals.count) 餐 · \(HealthDate.short(String(dt.createdAt.prefix(10)))) 存") {
                                                model.askApply(.day(dt.id, d.date))
                                            }.accessibilityIdentifier("dayPlan.tpl.\(dt.id)")
                                        }
                                    }
                                }
                            }
                        }
                        ForEach(Array(d.sections.enumerated()), id: \.element.id) { i, sec in section(i, sec) }
                        if model.dietPage?.clearText != nil {
                            Button("清空这一天的计划") { model.clearDayAsk = d.date }.font(.system(size: 13)).foregroundStyle(HealthColors.warn)
                                .accessibilityIdentifier("dayPlan.clear")
                        }
                    }.padding(.horizontal, 20).padding(.bottom, 30).frame(maxWidth: 520)
                }.scrollDismissesKeyboard(.interactively)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(t.background.ignoresSafeArea())
        }
    }

    @ViewBuilder func section(_ i: Int, _ sec: DayPlanDraft.Section) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(sec.name).font(.system(size: 15, weight: .semibold))
                if sec.skipped { StatusPill(text: "不吃", style: .skipped) }
                Spacer()
                if sec.logged { StatusPill(text: "✓ Logged", style: .done) }
                else if !sec.rows.isEmpty {
                    Button("删除这餐") { model.dayPlan?.sections[i].rows = [] }.font(.system(size: 12)).foregroundStyle(HealthColors.warn)
                        .accessibilityIdentifier("dayPlan.clearMeal.\(sec.session.rawValue)")
                }
            }
            if sec.logged {
                ForEach(Array(sec.rows.enumerated()), id: \.offset) { _, r in
                    HStack { Text(name(r.ingredientId)).font(.system(size: 13)); Spacer(); Text(r.text.isEmpty ? "适量" : r.text).font(.system(size: 13)) }
                        .foregroundStyle(t.muted)
                }
                SubText("已 Log 的餐在这里只读；要改先在 Diet 页 Undo", size: 10)
            } else {
                if sec.rows.isEmpty { SubText("没有", size: 12) }
                ForEach(Array(sec.rows.enumerated()), id: \.offset) { j, r in
                    let g = model.state.ingredient(r.ingredientId)
                    HStack(spacing: 8) {
                        Text(g?.name ?? r.ingredientId).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
                        TextField("适量", text: Binding(get: { model.dayPlan?.sections[safe: i]?.rows[safe: j]?.text ?? "" },
                                                       set: { v in if model.dayPlan?.sections[safe: i]?.rows.indices.contains(j) == true { model.dayPlan?.sections[i].rows[j].text = v } }))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 64).padding(.horizontal, 8).frame(minHeight: 34)
                            .background(t.paper, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(t.line))
                            .accessibilityLabel("\(sec.name) \(g?.name ?? "") 数量").accessibilityIdentifier("dayPlan.qty.\(sec.session.rawValue).\(j)")
                        Text(g.map { DietFormat.unit($0.unit.kind) } ?? "").font(.system(size: 11)).foregroundStyle(t.muted).frame(width: 34, alignment: .leading)
                        Button("×") { model.dayPlan?.sections[i].rows.remove(at: j) }.foregroundStyle(HealthColors.warn)
                            .accessibilityLabel("删除食材").accessibilityIdentifier("dayPlan.remove.\(sec.session.rawValue).\(j)")
                    }
                }
                Menu {
                    ForEach(model.pickerGroups, id: \.title) { group in
                        if !group.items.isEmpty {
                            Section(group.title) {
                                ForEach(group.items, id: \.id) { g in
                                    Button(g.name) {
                                        model.dayPlan?.sections[i].rows.append(.init(ingredientId: g.id, text: NumberText.plain(DietRules.defaultQty(g))))
                                    }
                                }
                            }
                        }
                    }
                } label: { Text("＋ 食材").font(.system(size: 12)).foregroundStyle(t.accent) }
                    .accessibilityIdentifier("dayPlan.add.\(sec.session.rawValue)")
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(sec.logged ? t.soft : t.paper, in: RoundedRectangle(cornerRadius: 16))
    }

    func name(_ id: String) -> String { model.state.ingredient(id)?.name ?? id }
}

/// 「清空」 confirmation: the day's unlogged meals are deleted; logged ones and the day's target stay.
struct ClearDayDialog: View {
    @ObservedObject var model: HealthController
    let date: String
    @EnvironmentObject var app: AppModel
    var body: some View {
        if let text = model.dietPage?.clearText {
            DimDialog(theme: app.theme) {
                Text(text.title).font(.system(size: 20, weight: .semibold))
                SubText(text.message, size: 13)
                HStack {
                    Spacer()
                    Button("取消") { model.clearDayAsk = nil }.prpButton(app.theme, .ghost)
                    Button("清空") { model.clearDay(date) }.prpButton(app.theme, .danger).accessibilityIdentifier("clearDay.ok")
                }.padding(.top, 6)
            }
        }
    }
}
