import SwiftUI
import HealthModel
import HealthDomain

/// mock v7 §5: after a training (or from 训练历史) — 1 pick the variants that went differently, 2 edit each one
/// (new variant or update the old one; the record stays), 3 save the training as a template.
struct SaveFlowSheet: View {
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        if let f = model.saveFlow {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch f.step {
                    case .pick: PickPage(model: model, f: f)
                    case .edit(let i): if i < f.drafts.count { VariantEditPage(model: model, draft: f.drafts[i], index: i, count: f.drafts.count).id(i) }
                    case .template: TemplatePage(model: model, draft: f.template)
                    }
                }.padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(t.background.ignoresSafeArea())
        }
    }
}

/// The step line: 1 选变体 · 2 改细节 · 3 存训练.
struct StepLine: View {
    let at: Int
    let labels: [String]
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        HStack(spacing: 6) {
            ForEach(Array(labels.enumerated()), id: \.offset) { i, l in
                VStack(alignment: .leading, spacing: 5) {
                    Capsule().fill(i < at ? t.accent.opacity(0.45) : i == at ? t.accent : t.line).frame(height: 3)
                    Text("\(i + 1) \(l)").font(.system(size: 10, weight: .semibold)).foregroundStyle(i <= at ? t.accent : t.muted)
                }
            }
        }
    }
}

private struct PickPage: View {
    @ObservedObject var model: HealthController
    let f: SaveFlow
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        HStack { SubText("训练已保存 ✓", size: 12); Spacer(); Button("关闭") { model.saveFlow = nil }.font(.system(size: 13)).foregroundStyle(t.accent) }
        StepLine(at: 0, labels: ["选变体", "改细节", "存训练"])
        Text("这次有 \(f.diffs.count) 个动作和计划不一样").font(.system(size: 19, weight: .bold))
        SubText("打开的会存成以后用的变体（下一页可以改）。这次的记录不变。", size: 12)
        ForEach(f.diffs) { d in
            let on = f.picked.contains(d.id)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.name + (d.member.map { "  \($0)" } ?? "")).font(.system(size: 15, weight: .semibold))
                        SubText(d.variant, size: 11)
                    }
                    Spacer()
                    Toggle("存", isOn: Binding(get: { on }, set: { v in
                        if v { model.saveFlow?.picked.insert(d.id) } else { model.saveFlow?.picked.remove(d.id) }
                    })).labelsHidden().tint(t.accent).accessibilityIdentifier("save.pick.\(d.exerciseId)")
                }
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 3) {
                    GridRow { Text(""); SubText("计划", size: 10); SubText("实际", size: 10) }
                    ForEach(d.rows, id: \.key) { r in
                        GridRow {
                            SubText(r.key, size: 11)
                            Text(r.plan).font(.system(size: 12).monospacedDigit())
                            Text(r.actual).font(.system(size: 12, weight: r.differs ? .bold : .regular).monospacedDigit())
                                .foregroundStyle(r.differs ? t.accent : t.ink)
                        }
                    }
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(on ? t.paper : t.soft, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? t.accent : .clear, lineWidth: 1.5))
        }
        HStack {
            Button("都不存") { model.saveFlow?.picked = []; model.saveFlowNext() }.prpButton(t, .ghost).accessibilityIdentifier("save.none")
            Spacer()
            Button(f.picked.isEmpty ? "下一步 ›" : "下一步 · \(f.picked.count) 个 ›") { model.saveFlowNext() }.prpButton(t)
                .accessibilityIdentifier("save.next")
        }
    }
}

private struct VariantEditPage: View {
    @ObservedObject var model: HealthController
    @State var draft: VariantSaveDraft
    let index: Int
    let count: Int
    @State private var fields: [String: String] = [:]
    @State private var prTest = false
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, s = model.state, x = s.exercise(draft.exerciseId)
        let uses = draft.plannedUses ?? 0
        HStack {
            Button("‹ 上一步") { model.saveFlow?.step = index == 0 ? .pick : .edit(index - 1) }.font(.system(size: 13)).foregroundStyle(t.accent)
            Spacer()
            Text("\(x.flatMap { s.category($0.categoryId)?.name } ?? "") · \(index + 1) / \(count)").font(.system(size: 14, weight: .semibold))
            Spacer()
            Button("跳过这个") { model.saveFlowVariant(nil, at: index) }.font(.system(size: 13)).foregroundStyle(t.accent).accessibilityIdentifier("save.skip")
        }
        StepLine(at: 1, labels: ["选变体", "改细节", "存训练"])
        Segmented(theme: t, options: [(true, "存为新变体"), (false, "更新「\(x?.name ?? "")」")], selection: $draft.asNew)
            .accessibilityIdentifier("save.mode")
        if !draft.asNew && uses > 0 { SubText("会影响以后 \(uses) 次训练计划", size: 11).foregroundStyle(HealthColors.warn) }
        FieldBox(label: "变体名字", text: $draft.name, id: "save.name")
        SubText("下面按这次实际预填，改的是以后用的计划，这次的记录不变。", size: 11)
        switch draft.form {
        case .setsReps:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                box("sets", "组数"); box("reps", "次数"); box("repsMax", "次数上限")
                box("w", "重量 \(model.weightUnit.rawValue)"); box("rir", "RIR"); box("rest", "休息 s")
            }
            Toggle("PR 测试", isOn: $prTest).font(.system(size: 13)).tint(t.accent)
        case .timed:
            FieldBox(label: "每组时长 s（逗号分隔）", text: bind("durs"), keyboard: .numbersAndPunctuation, id: "save.durs")
            box("rest", "组间休息 s")
        case .run:
            SubText("分段（每行：名称 分钟 [速度] [坡度%]）", size: 11)
            TextEditor(text: bind("segs")).font(.system(size: 14)).frame(minHeight: 110).padding(6)
                .background(t.paper, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(t.line))
                .accessibilityIdentifier("save.segs")
        }
        HStack {
            Spacer()
            Button(index + 1 < count ? "保存 · 下一个 ›" : "保存 ›") { model.saveFlowVariant(collect(), at: index) }.prpButton(t)
                .accessibilityIdentifier("save.variant")
        }
        .onAppear { load() }
    }

    func bind(_ k: String) -> Binding<String> { Binding(get: { fields[k] ?? "" }, set: { fields[k] = $0 }) }
    func box(_ k: String, _ label: String) -> some View { FieldBox(label: label, text: bind(k), keyboard: .decimalPad, id: "save.\(k)") }

    func load() {
        let f = model.format
        switch draft.form {
        case .setsReps(let g):
            fields = ["sets": g.sets.map(String.init) ?? "", "reps": g.reps.map(String.init) ?? "", "repsMax": g.repsMax.map(String.init) ?? "",
                      "w": g.weightKg.map { NumberText.plain(f.displayWeight($0)) } ?? "", "rir": g.rir.map(String.init) ?? "",
                      "rest": g.restSec.map { NumberText.plain($0) } ?? ""]
            prTest = g.prTest
        case .timed(let d, let r): fields = ["durs": d, "rest": r.map { NumberText.plain($0) } ?? ""]
        case .run(let lines): fields = ["segs": lines]
        }
    }

    func collect() -> VariantSaveDraft {
        var d = draft
        func n(_ k: String) -> Double? { Double((fields[k] ?? "").trimmingCharacters(in: .whitespaces)) }
        switch draft.form {
        case .setsReps(var g):
            g.sets = n("sets").map { Int($0) }; g.reps = n("reps").map { Int($0) }; g.repsMax = n("repsMax").map { Int($0) }
            g.weightKg = n("w").map { model.weightUnit == .lb ? $0 / TrainFormat.poundsPerKg : $0 }
            g.rir = n("rir").map { Int($0) }; g.restSec = n("rest"); g.prTest = prTest
            d.form = .setsReps(g)
        case .timed: d.form = .timed(durations: fields["durs"] ?? "", restSec: n("rest"))
        case .run: d.form = .run(lines: fields["segs"] ?? "")
        }
        return d
    }
}

private struct TemplatePage: View {
    @ObservedObject var model: HealthController
    @State var draft: SessionTemplateDraft
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, s = model.state
        HStack {
            if model.saveFlow?.diffs.isEmpty == false {
                Button("‹ 上一步") { model.saveFlow?.step = .pick }.font(.system(size: 13)).foregroundStyle(t.accent)
            }
            Spacer()
            Button("关闭") { model.saveFlow = nil }.font(.system(size: 13)).foregroundStyle(t.accent)
        }
        StepLine(at: 2, labels: ["选变体", "改细节", "存训练"])
        Text("把这次训练存起来？").font(.system(size: 19, weight: .bold))
        SubText("以后新建训练时，在最上面一点就能加进来。", size: 12)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(TrainSave.typeName(draft.type)).font(.system(size: 10, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 2)
                    .background(t.lime, in: Capsule())
                Spacer()
                SubText("⏱", size: 11)
                TextField("min", text: $draft.plannedMin).keyboardType(.numberPad).font(.system(size: 12)).frame(width: 40)
                    .multilineTextAlignment(.center).padding(.vertical, 3).background(t.soft, in: Capsule()).accessibilityIdentifier("tpl.minutes")
                TextField("开始", text: $draft.plannedStart).keyboardType(.numbersAndPunctuation).font(.system(size: 12)).frame(width: 52)
                    .multilineTextAlignment(.center).padding(.vertical, 3).background(t.soft, in: Capsule()).accessibilityIdentifier("tpl.start")
            }
            TextField("名字", text: $draft.name).font(.system(size: 22, weight: .bold)).accessibilityIdentifier("tpl.name")
            ForEach(Array(draft.items.enumerated()), id: \.offset) { i, it in
                HStack(spacing: 10) {
                    Text("\(i + 1)").font(.system(size: 11, weight: .bold)).frame(width: 22, height: 22).background(t.soft, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        if let e = it.exerciseId, let x = s.exercise(e) {
                            Text(s.category(x.categoryId)?.name ?? "").font(.system(size: 13, weight: .semibold))
                            SubText(x.name, size: 11)
                        } else if let id = it.supersetId, let ss = s.superset(id) {
                            Text("超级组").font(.system(size: 13, weight: .semibold)); SubText("\(ss.name) · \(ss.rounds) 轮", size: 11)
                        }
                    }
                    Spacer()
                    if let e = it.exerciseId, model.saveFlow?.replacing.values.contains(e) == true {
                        Text("新").font(.system(size: 9, weight: .bold)).padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color(red: 0.98, green: 0.95, blue: 0.87), in: Capsule()).foregroundStyle(Color(red: 0.54, green: 0.42, blue: 0.16))
                    }
                    Button("↑") { draft.items.swapAt(i, i - 1) }.disabled(i == 0).foregroundStyle(t.muted)
                    Button("×") { draft.items.remove(at: i) }.foregroundStyle(HealthColors.warn)
                }.padding(.vertical, 6)
                Divider()
            }
            if let v = draft.video { SubText("▶ \(v.title) · \(v.durationMin) min", size: 12) }
        }
        .padding(14).background(t.paper, in: RoundedRectangle(cornerRadius: 20))
        .overlay(alignment: .top) { RoundedRectangle(cornerRadius: 3).fill(t.accent).frame(height: 5).padding(.horizontal, 14) }
        HStack {
            Button("不存") { model.saveFlow = nil }.prpButton(t, .ghost).accessibilityIdentifier("tpl.no")
            Spacer()
            Button("存为训练模板") { model.saveFlowTemplate(draft) }.prpButton(t).accessibilityIdentifier("tpl.save")
        }
    }
}
