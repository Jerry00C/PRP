import SwiftUI
import HealthModel
import HealthDomain

/// mock v7 §6: 「保存…」 — step 1 what (单餐 / 整天, which meals; a week: logged only or all), step 2 the details
/// (name, quantities); the day's records stay as they are.
struct DietSaveSheet: View {
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        if let f = model.dietSave {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if f.step == 0 { pick(f, t) } else if let d = f.draft { DietDraftEditor(model: model, draft: d, canBack: f.kind != .meal || f.step == 1 && f.picked.count > 1) }
                }.padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(t.background.ignoresSafeArea())
        }
    }

    @ViewBuilder func pick(_ f: DietSaveFlow, _ t: Theme) -> some View {
        HStack { SubText(f.kind == .week ? "\(HealthDate.short(f.date)) 那周" : "\(HealthDate.short(f.date)) \(HealthDate.weekdayName(f.date))", size: 12); Spacer()
            Button("关闭") { model.dietSave = nil }.font(.system(size: 13)).foregroundStyle(t.accent) }
        StepLine(at: 0, labels: ["选内容", "改细节"])
        Text(f.kind == .week ? "保存这一周的饮食" : "保存这一天的饮食").font(.system(size: 19, weight: .bold))
        if f.kind == .week {
            Segmented(theme: t, options: [(true, "只存已 Log 的"), (false, "计划里的全部")],
                      selection: Binding(get: { model.dietSave?.onlyLogged ?? true }, set: { model.dietSave?.onlyLogged = $0 }))
            SubText("存周一到周日每天的餐。下一步可以改。", size: 12)
        } else {
            HStack(spacing: 10) {
                kindCard("🍽", "单餐", "存一餐，以后放进某一餐", f.kind == .meal, t) {
                    model.dietSave?.kind = .meal; model.dietSave?.picked = Set(f.picked.prefix(1))
                }
                kindCard("☀︎", "整天", "存几餐，以后放进某一天", f.kind == .day, t) { model.dietSave?.kind = .day }
            }
            Remote(model, "v1/health/days/\(f.date)/meal-picks", as: MealPicks.self) { mp in
            HStack {
                Text(f.kind == .meal ? "选一餐" : "包括哪些餐").font(.system(size: 13, weight: .semibold)); Spacer()
                if f.kind == .day {
                    Button("只选已 Log 的") { model.dietSave?.picked = Set(mp.defaultPicked) }.font(.system(size: 12))
                    Button("全选") { model.dietSave?.picked = Set(mp.picks.map(\.id)) }.font(.system(size: 12))
                }
            }.foregroundStyle(t.accent)
            let picks = mp.picks
            ForEach(picks) { p in
                let on = f.picked.contains(p.id)
                Button {
                    if f.kind == .meal { model.dietSave?.picked = [p.id] }
                    else if on { model.dietSave?.picked.remove(p.id) } else { model.dietSave?.picked.insert(p.id) }
                } label: {
                    HStack(spacing: 12) {
                        Text(on ? "✓" : "").font(.system(size: 12, weight: .bold)).frame(width: 22, height: 22)
                            .background(on ? t.accent : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(on ? t.accent : t.line, lineWidth: 1.5)).foregroundStyle(t.paper)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(p.name).font(.system(size: 14, weight: .semibold))
                                Text(p.status == .logged ? "✓ Logged" : p.status == .skipped ? "不吃" : "计划").font(.system(size: 10))
                                    .padding(.horizontal, 7).padding(.vertical, 1)
                                    .background(p.status == .logged ? t.accent : t.soft, in: Capsule()).foregroundStyle(p.status == .logged ? t.paper : t.muted)
                            }
                            Text(p.items).font(.system(size: 11)).foregroundStyle(t.muted).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Text("\(p.kcal)").font(.system(size: 15, weight: .bold).monospacedDigit()) + Text(" kcal").font(.system(size: 10)).foregroundColor(t.muted)
                    }
                    .padding(12).background(on ? t.paper : t.soft, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? t.accent : .clear, lineWidth: 1.5))
                }.buttonStyle(.plain).foregroundStyle(t.ink).accessibilityIdentifier("dietSave.pick.\(p.id)")
            }
            let kcal = picks.filter { f.picked.contains($0.id) }.reduce(0) { $0 + $1.kcal }
            HStack {
                Text("已选 \(f.picked.count) 餐").font(.system(size: 12))
                Text("\(kcal) kcal").font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading)
                Button("下一步 ›") { model.dietSaveNext() }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).padding(.vertical, 8)
                    .background(t.lime, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(t.ink).accessibilityIdentifier("dietSave.next")
            }.padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8).background(t.ink, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(t.paper)
            }
        }
        if f.kind == .week {
            HStack { Spacer(); Button("下一步 ›") { model.dietSaveNext() }.prpButton(t).accessibilityIdentifier("dietSave.next") }
        }
    }

    func kindCard(_ icon: String, _ title: String, _ sub: String, _ on: Bool, _ t: Theme, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 3) {
                Text(icon).font(.system(size: 20)); Text(title).font(.system(size: 15, weight: .semibold))
                Text(sub).font(.system(size: 11)).foregroundStyle(t.muted).multilineTextAlignment(.leading)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(on ? t.lime : t.paper, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(on ? t.accent : t.line, lineWidth: 1.5))
        }.buttonStyle(.plain).foregroundStyle(t.ink).accessibilityIdentifier("dietSave.kind.\(title)")
    }
}

/// Step 2 (also 模板管理 → 改): name, the totals, every meal's ingredients with − ＋ (changed ones underlined).
struct DietDraftEditor: View {
    @ObservedObject var model: HealthController
    @State var draft: DietTemplateDraft
    var canBack = true
    var onSave: ((DietTemplateDraft) -> Void)? = nil
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, s = model.state
        HStack {
            if canBack && model.dietSave != nil { Button("‹ 上一步") { model.dietSave?.step = 0 }.font(.system(size: 13)).foregroundStyle(t.accent) }
            Spacer()
            Button("关闭") { model.dietSave = nil; model.templateEdit = nil }.font(.system(size: 13)).foregroundStyle(t.accent)
        }
        if model.dietSave != nil { StepLine(at: 1, labels: ["选内容", "改细节"]) }
        TextField("名字", text: $draft.name).font(.system(size: 20, weight: .bold)).accessibilityIdentifier("dietSave.name")
        RemoteCompute(model, "v1/health/diet-templates/total", draft, as: Macro.self) { total in
        let m = total ?? .zero
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(Int(m.kcal.rounded()))").font(.system(size: 24, weight: .bold).monospacedDigit())
                SubText(draft.kind == .week ? "kcal · 一周" : "kcal", size: 10)
            }
            VStack(spacing: 5) {
                bar("P", m.protein, 200, Color(red: 0.49, green: 0.60, blue: 0.42), t)
                bar("C", m.carb, 300, Color(red: 0.84, green: 0.68, blue: 0.33), t)
                bar("F", m.fat, 100, Color(red: 0.79, green: 0.54, blue: 0.42), t)
            }
        }.padding(12).background(t.soft, in: RoundedRectangle(cornerRadius: 16))
        }
        ForEach(Array(draft.days.enumerated()), id: \.offset) { di, day in
            if draft.kind == .week { Text(["周一", "周二", "周三", "周四", "周五", "周六", "周日"][di]).font(.system(size: 13, weight: .semibold)).padding(.top, 4) }
            if draft.kind == .week && day.isEmpty { SubText("没有餐", size: 11) }
            ForEach(Array(day.enumerated()), id: \.offset) { mi, meal in
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(s.mealName(meal.mealSession)).font(.system(size: 14, weight: .semibold)); Spacer()
                        RemoteCompute(model, "v1/health/macro", ItemsInput(items: meal.items), as: Macro.self) { mm in
                            SubText("\(Int((mm?.kcal ?? 0).rounded())) kcal", size: 11)
                        }
                        Button("×") { draft.days[di].remove(at: mi) }.foregroundStyle(HealthColors.warn)
                    }
                    ForEach(Array(meal.items.enumerated()), id: \.offset) { ii, it in
                        let g = s.ingredient(it.ingredientId), step = g?.unit.kind == .per100g ? 10.0 : 1.0
                        HStack {
                            Text(g?.name ?? it.ingredientId).font(.system(size: 13)).lineLimit(1)
                            Spacer()
                            if let q = it.qty {
                                Button("−") { draft.days[di][mi].items[ii].qty = max(step, q - step) }.frame(width: 28, height: 28).background(t.soft, in: RoundedRectangle(cornerRadius: 8))
                                Text("\(DietFormat.qty(q)) \(DietFormat.unit(g?.unit.kind ?? .per100g))").font(.system(size: 13, weight: .semibold).monospacedDigit()).frame(minWidth: 64)
                                Button("＋") { draft.days[di][mi].items[ii].qty = q + step }.frame(width: 28, height: 28).background(t.soft, in: RoundedRectangle(cornerRadius: 8))
                            } else { SubText("适量", size: 12) }
                            Button("×") { draft.days[di][mi].items.remove(at: ii) }.foregroundStyle(t.muted)
                        }.buttonStyle(.plain)
                    }
                }.padding(12).background(t.paper, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(t.line))
            }
        }
        SubText("改的只是存下来的计划，那天的记录不变。", size: 11)
        Button("保存") { if let onSave { onSave(draft) } else { model.saveDietTemplate(draft) } }.prpButton(t, block: true).accessibilityIdentifier("dietSave.save")
    }

    func bar(_ k: String, _ v: Double, _ scale: Double, _ c: Color, _ t: Theme) -> some View {
        HStack(spacing: 6) {
            Text(k).font(.system(size: 10)).foregroundStyle(t.muted).frame(width: 10)
            GeometryReader { g in Capsule().fill(t.paper).overlay(alignment: .leading) { Capsule().fill(c).frame(width: g.size.width * min(1, v / scale)) } }.frame(height: 6)
            Text("\(Int(v.rounded()))").font(.system(size: 11, weight: .semibold).monospacedDigit()).frame(width: 34, alignment: .trailing)
        }
    }
}

/// Saved days / weeks as cards (编辑整天, Diet 本周): name, kcal, P/C/F split, when saved.
struct DietTemplateCard: View {
    let name: String
    let kcal: Int
    let macro: Macro
    let sub: String
    let tap: () -> Void
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, total = max(1, macro.protein * 4 + macro.carb * 4 + macro.fat * 9)
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 7) {
                HStack { Text(name).font(.system(size: 13, weight: .bold)).lineLimit(1); Spacer()
                    Text("＋").frame(width: 24, height: 24).background(t.accent, in: Circle()).foregroundStyle(t.paper) }
                (Text("\(kcal)").font(.system(size: 20, weight: .bold)) + Text(" kcal").font(.system(size: 11)).foregroundColor(t.muted))
                GeometryReader { g in
                    HStack(spacing: 2) {
                        Capsule().fill(Color(red: 0.49, green: 0.60, blue: 0.42)).frame(width: g.size.width * macro.protein * 4 / total)
                        Capsule().fill(Color(red: 0.84, green: 0.68, blue: 0.33)).frame(width: g.size.width * macro.carb * 4 / total)
                        Capsule().fill(Color(red: 0.79, green: 0.54, blue: 0.42))
                    }
                }.frame(height: 6)
                SubText(sub, size: 10)
            }.padding(12).frame(width: 172, alignment: .leading).background(t.lime, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).foregroundStyle(t.ink)
    }
}
