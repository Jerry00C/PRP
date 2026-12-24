import SwiftUI
import HealthModel
import HealthDomain
import CloudCore

/// Mine (Spec「Mine」, mock mine): 动作 / 训练 / 饮食 / 食物 / 目标. Rules and copy come from `MineRules`.
struct MineView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: HealthController
    var t: Theme { app.theme }

    var body: some View {
        SubTabPage(tabs: MineTab.allCases, selection: model.mineTab) {
            PageTitle("Mine")
            if let account = app.account { ProfileCard(account: account) }
            Segmented(theme: t, options: MineTab.allCases.map { ($0, $0.rawValue) }, selection: $model.mineTab)
        } content: { tab in
            switch tab {
            case .library: LibraryTab(model: model)
            case .training: TrainingHistoryTab(model: model)
            case .meals: MealHistoryTab(model: model)
            case .foods: FoodsTab(model: model)
            case .goals: GoalsTab(model: model)
            case .templates: TemplatesTab(model: model)
            }
        }
    }
}

/// Number text field helpers.
func num(_ s: String) -> Double? { Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "，", with: ".").replacingOccurrences(of: ",", with: ".")) }
func numText(_ v: Double?) -> String { v.map { NumberText.plain(($0 * 100).rounded() / 100) } ?? "" }

struct ListRowButton<Content: View>: View {
    let action: () -> Void
    @ViewBuilder var content: Content
    @EnvironmentObject var app: AppModel
    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) { content }.padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).overlay(alignment: .bottom) { app.theme.line.frame(height: 1) }
    }
}

struct SearchField: View {
    let placeholder: String
    @Binding var text: String
    @EnvironmentObject var app: AppModel
    var body: some View {
        TextField(placeholder, text: $text).font(.system(size: 14)).padding(.horizontal, 12).frame(minHeight: 40)
            .background(app.theme.paper, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(app.theme.line))
            .accessibilityLabel(placeholder)
    }
}

// MARK: - 动作库

struct LibraryTab: View {
    @ObservedObject var model: HealthController
    @State private var query = ""
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        HStack(spacing: 10) {
            SearchField(placeholder: "搜索动作或部位", text: $query)
            Button("＋ 动作") { model.mineDialog = .category(nil) }.prpButton(t, .ghost, small: true).accessibilityIdentifier("lib.new")
            Button("＋ 超级组") { model.supersetFormOpen = true }.prpButton(t, .ghost, small: true).accessibilityIdentifier("lib.newSuperset")
        }
        HStack(spacing: 6) {
            ForEach([(nil, "全部"), (CategoryType.weight, "力量"), (.run, "跑步")], id: \.1) { k, n in      // no yoga (mock v4)
                ChipButton(label: n, selected: !model.librarySupersetsOnly && model.libraryType == k, small: true) {
                    model.libraryType = k; model.librarySupersetsOnly = false
                }
            }
            ChipButton(label: "超级组", selected: model.librarySupersetsOnly, small: true) { model.librarySupersetsOnly = true }
                .accessibilityIdentifier("lib.filter.supersets")
        }
        let q = query.isEmpty ? [] : [URLQueryItem(name: "q", value: query)]
        if !model.librarySupersetsOnly {
        Remote(model, "v1/health/library", q + (model.libraryType.map { [URLQueryItem(name: "type", value: $0.rawValue)] } ?? []),
               as: [LibraryRow].self) { rows in
        Card(theme: t) {
            if rows.isEmpty { SubText("暂无动作") }
            ForEach(rows) { r in
                ListRowButton(action: { model.mineDialog = .category(r.id) }) {
                    Text(r.hasVideo ? "▶" : ["weight": "↗", "yoga": "◡", "run": "≫"][r.type.rawValue]!).frame(width: 34, height: 34)
                        .background(r.hasVideo ? t.lime : t.soft, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.name).font(.system(size: 14, weight: .semibold))
                        SubText(r.subtitle, size: 11)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        if let pr = r.pr { SubText("PR", size: 9); Text(pr).font(.system(size: 13, weight: .semibold)) } else { SubText("—") }
                    }
                }.accessibilityIdentifier("lib.row.\(r.id)")
            }
        }
        }
        }
        // mock v7 §1: the supersets, under a divider at the end of 全部 (or alone with 「超级组」)
        if model.librarySupersetsOnly || model.libraryType == nil {
        Remote(model, "v1/health/supersets", q, as: [SupersetLibraryRow].self) { ssRows in
        if !ssRows.isEmpty || model.librarySupersetsOnly {
            if !model.librarySupersetsOnly {
                HStack(spacing: 10) {
                    Rectangle().fill(t.line).frame(height: 1)
                    Text("超级组 · \(ssRows.count)").font(.system(size: 12, weight: .semibold)).foregroundStyle(t.muted).fixedSize()
                    Rectangle().fill(t.line).frame(height: 1)
                }.accessibilityIdentifier("lib.supersets")
            }
            Card(theme: t) {
                if ssRows.isEmpty { SubText("暂无超级组") }
                ForEach(ssRows) { r in
                    ListRowButton(action: { model.mineDialog = .superset(r.id) }) {
                        Text("⇄").frame(width: 34, height: 34).background(t.soft, in: RoundedRectangle(cornerRadius: 9))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.leading)
                            SubText(r.detail, size: 11)
                        }
                        Spacer()
                        SubText(r.uses > 0 ? "用过 \(r.uses) 次" : "没用过", size: 10)
                    }.accessibilityIdentifier("lib.superset.\(r.id)")
                }
            }
        }
        }
        }
    }
}

/// 动作库 · 超级组 (mock v7 §1): name, the exercises in order (A1, A2 … with what each does per round),
/// rounds and the rest between rounds; exercises change only without records; delete only when unused.
struct SupersetEditorDialog: View {
    @ObservedObject var model: HealthController
    @State var draft: SupersetDraft
    let uses: Int, recorded: Int
    @State private var armed = false
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, s = model.state
        let locked = recorded > 0
        let type = draft.exerciseIds.first.flatMap { s.exercise($0) }.flatMap { s.category($0.categoryId)?.type } ?? .weight
        DimDialog(theme: t, alwaysScroll: true) {
            HStack {
                Button("取消") { model.mineDialog = nil }.font(.system(size: 13)).foregroundStyle(t.accent)
                Spacer()
                StatusPill(text: uses == 0 ? "超级组" : "超级组 · 用过 \(uses) 次", style: .planned)
                Spacer()
                Button("保存") { model.saveSuperset(draft) }.prpButton(t, small: true).accessibilityIdentifier("ssEdit.save")
            }
            FieldBox(label: "名字", text: $draft.name, id: "ssEdit.name")
            Remote(model, "v1/health/superset-members", draft.exerciseIds.map { URLQueryItem(name: "ids", value: $0) },
                   as: [SupersetMember].self) { members in
            VStack(spacing: 8) {
                ForEach(Array(members.prefix(draft.exerciseIds.count).enumerated()), id: \.offset) { i, m in
                    HStack(spacing: 12) {
                        Text(m.tag).font(.system(size: 12, weight: .bold)).frame(width: 34, height: 34)
                            .background(i % 2 == 0 ? t.accent : Theme(palette: "quiet").accent, in: RoundedRectangle(cornerRadius: 11)).foregroundStyle(t.paper)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(m.name).font(.system(size: 14, weight: .semibold))
                            SubText("变体 · \(m.variant)", size: 10)
                            Text(m.detail).font(.system(size: 11)).foregroundStyle(t.muted)
                                .padding(.horizontal, 8).padding(.vertical, 2).background(t.soft, in: Capsule())
                        }
                        Spacer(minLength: 0)
                        if !locked {
                            VStack(spacing: 2) {
                                Button("↑") { draft.exerciseIds.swapAt(i, i - 1) }.disabled(i == 0)
                                Button("↓") { draft.exerciseIds.swapAt(i, i + 1) }.disabled(i >= draft.exerciseIds.count - 1)
                            }.font(.system(size: 13)).foregroundStyle(t.muted)
                            Button("×") { draft.exerciseIds.remove(at: i) }.foregroundStyle(HealthColors.warn).accessibilityIdentifier("ssEdit.remove.\(i)")
                        }
                    }
                    .padding(12).background(t.paper, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(t.line))
                }
            }
            }
            if !locked {
                Remote(model, "v1/health/plan-picker", [URLQueryItem(name: "type", value: type.rawValue)], as: PlanPicker.self) { p in
                Menu {
                    ForEach(p.categories) { c in
                        Section(c.name) { ForEach(c.variants) { v in Button("\(v.name) · \(v.detail)") { if !draft.exerciseIds.contains(v.id) { draft.exerciseIds.append(v.id) } } } }
                    }
                } label: {
                    Text("＋ 加一个动作").font(.system(size: 13)).foregroundStyle(t.accent).frame(maxWidth: .infinity, minHeight: 40)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(t.line, style: StrokeStyle(lineWidth: 1.5, dash: [5])))
                }.accessibilityIdentifier("ssEdit.add")
                }
            }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    SubText("轮数", size: 11)
                    Stepper(value: Binding(get: { Int(draft.rounds) ?? 1 }, set: { draft.rounds = "\($0)" }), in: 1...20) {
                        Text(draft.rounds).font(.system(size: 17, weight: .semibold)).accessibilityIdentifier("ssEdit.rounds")
                    }
                }.padding(10).background(t.soft, in: RoundedRectangle(cornerRadius: 14))
                FieldBox(label: "每轮休息 s（可写区间）", text: $draft.rest, keyboard: .numbersAndPunctuation, id: "ssEdit.rest")
            }
            SubText("1 轮 = 每个动作做一组，再休息。\(draft.rounds) 轮 = 每个动作各 \(draft.rounds) 组。变体自己的组数和组间休息在超级组里不用。", size: 11)
                .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(t.soft, in: RoundedRectangle(cornerRadius: 12))
            if locked {
                SubText("已有 \(recorded) 次记录：动作不能换（换动作请新建超级组），名字、轮数、休息随时能改。", size: 11)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color(red: 0.98, green: 0.95, blue: 0.87), in: RoundedRectangle(cornerRadius: 12))
            }
            Button(uses == 0 ? (armed ? "确认删除？" : "删除超级组") : "删除超级组") {
                if uses == 0 { if armed { model.deleteSuperset(draft.id) } else { armed = true } } else { model.deleteSuperset(draft.id) }
            }.font(.system(size: 14)).foregroundStyle(HealthColors.warn).frame(maxWidth: .infinity).accessibilityIdentifier("ssEdit.delete")
        }
    }
}

struct CategoryDialog: View {
    @ObservedObject var model: HealthController
    let id: String?
    @State private var d = CategoryDraft(id: nil, name: "", type: .weight, muscles: "", cue: "", prKg: nil, videoURL: "")
    @State private var pr = ""
    @State private var loaded = false
    @State private var variantName = ""
    @State private var variantKind = "setsReps"
    @State private var form = SetsRepsForm()
    @State private var fields: [String: String] = [:]
    @State private var showAdd = false
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    func field(_ key: String, _ label: String, _ initial: String = "") -> some View {
        FieldBox(label: label, text: Binding(get: { fields[key] ?? initial }, set: { fields[key] = $0 }), keyboard: .decimalPad, id: "vf.\(key)")
    }

    var body: some View {
        let c = id.flatMap { model.state.category($0) }, f = model.format
        DimDialog(theme: t, alwaysScroll: true) {
            HStack { Text(c?.name ?? "新动作").font(.system(size: 20, weight: .semibold)); Spacer()
                StatusPill(text: c.map { ["weight": "力量", "yoga": "瑜伽", "run": "跑步"][$0.type.rawValue]! } ?? "New", style: .planned) }
            if let c {
                VideoBox(video: c.video)
                if c.type != .run {
                    HStack { SubText("PR"); Text(c.prKg.map { f.weight($0) } ?? "—").font(.system(size: 17, weight: .semibold)); Spacer()
                        SubText("由「PR test」变体自动更新", size: 10) }
                }
            }
            FieldBox(label: "名称", text: $d.name, id: "cat.name")
            VStack(alignment: .leading, spacing: 5) {
                SubText("类型", size: 11)
                Segmented(theme: t, options: [(CategoryType.weight, "力量"), (.run, "跑步")], selection: $d.type)
            }
            if d.type != .run {                                       // a run has no muscles / PR
                FieldBox(label: "目标肌群（逗号分隔）", text: $d.muscles, id: "cat.muscles")
                FieldBox(label: "PR · \(model.weightUnit.rawValue)（可选，可手动修改）", text: $pr, keyboard: .decimalPad, id: "cat.pr")
            }
            FieldBox(label: "动作要点", text: $d.cue, id: "cat.cue")
            FieldBox(label: "视频链接", text: $d.videoURL, keyboard: .URL, placeholder: "YouTube 或 .mp4 链接", id: "cat.url")
            if c?.video != nil && !d.removeVideo {
                Button("移除视频") { d.removeVideo = true; d.videoURL = "" }.font(.system(size: 12))
            }
            if let c { variants(c) } else { SubText("保存后接着加变体（\(d.type == .run ? "跑步分段" : "组数 · 次数 或 计时")）", size: 11) }
            HStack {
                if let c { Button("删除") { model.mineDialog = .deleteCategory(c.id) }.font(.system(size: 13)).foregroundStyle(HealthColors.warn) }
                Spacer()
                Button("Cancel") { model.mineDialog = nil }.prpButton(t, .ghost)
                Button("Save") {
                    var draft = d
                    draft.prKg = num(pr).map { model.weightUnit == .lb ? $0 / TrainFormat.poundsPerKg : $0 }
                    model.saveCategory(draft) { saved in
                        if id == nil { model.openVariantForm = true; model.mineDialog = .category(saved) } else { model.mineDialog = nil }
                    }
                }.prpButton(t).accessibilityIdentifier("cat.save")
            }.padding(.top, 8)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let c { d = CategoryDraft(category: c); pr = c.prKg.map { numText(f.displayWeight($0)) } ?? "" }
            else { d.type = model.libraryType ?? .weight }
            let first = model.state.exercises.first { $0.categoryId == id }?.setting.kind
            variantKind = first ?? (d.type == .run ? "run" : d.type == .yoga ? "timed" : "setsReps")
            if model.openVariantForm { model.openVariantForm = false; showAdd = true }
        }
    }

    @ViewBuilder func variants(_ c: ExerciseCategory) -> some View {
        let vs = model.state.exercises.filter { $0.categoryId == c.id }, f = model.format
        Text("变体 · \(vs.count)").font(.system(size: 16, weight: .semibold)).padding(.top, 10)
        if vs.isEmpty { SubText("还没有变体") }
        ForEach(vs, id: \.id) { x in
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(x.name).font(.system(size: 13, weight: .semibold)); Spacer()
                    Button("编辑") { model.adjustTarget = .variant(x.id) }.font(.system(size: 12)).accessibilityIdentifier("variant.edit.\(x.id)")
                    ConfirmLink(label: "×", confirm: "确认删除") { model.deleteVariant(x.id) }.accessibilityLabel("删除变体")
                }
                SubText(f.setting(x.setting), size: 11)
                if case .run(let r) = x.setting { SubText(r.segments.map(f.segment).joined(separator: " · "), size: 10) }
                Remote(model, "v1/health/variants/\(x.id)/history", as: VariantUse.self) { u in
                    ForEach(u.history, id: \.self) { SubText($0, size: 10) }
                }
                Text("ID \(x.id)").font(.system(size: 9)).foregroundStyle(t.muted)
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(t.soft, in: RoundedRectangle(cornerRadius: 10))
        }
        DisclosureGroup("＋ 新变体", isExpanded: $showAdd) {
            VStack(alignment: .leading, spacing: 10) {
                FieldBox(label: "名称", text: $variantName, placeholder: c.type == .run ? "例如 Z2 30 分钟" : "例如 70% PR 5×5", id: "vf.name")
                // a run exercise only takes 跑步分段; a 力量 one 组数 · 次数 or 计时
                if c.type != .run {
                    Segmented(theme: t, options: [("setsReps", "组数 · 次数"), ("timed", "计时")], selection: $variantKind)
                }
                switch variantKind {
                case "setsReps":
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        field("sets", "组数", "3"); field("reps", "次数", "10"); field("repsMax", "次数上限（可选）")
                        field("w", "重量 · \(model.weightUnit.rawValue)（0 = 待定）", "0"); field("rir", "RIR（上限）", "3")
                        field("rirMin", "RIR 下限（可选）"); field("rest", "建议休息 s", "90")
                    }
                    Toggle("每侧（/侧）", isOn: $form.perSide).font(.system(size: 13))
                    Toggle("自重（重量为附加重量）", isOn: $form.bodyweight).font(.system(size: 13))
                    Toggle("PR 测试（完成后用最大重量更新 PR）", isOn: $form.prTest).font(.system(size: 13))
                case "timed":
                    FieldBox(label: "每组时长 s（逗号分隔，可不同）", text: Binding(get: { fields["durs"] ?? "" }, set: { fields["durs"] = $0 }),
                             keyboard: .numbersAndPunctuation, placeholder: "60, 45, 30", id: "vf.durs")
                    field("rest", "组间休息 s", "30")
                default:
                    VStack(alignment: .leading, spacing: 5) {
                        SubText("分段（每行：名称 分钟 [速度] [坡度%]，速度按 km/h，也可写 mph）", size: 11)
                        TextEditor(text: Binding(get: { fields["segs"] ?? "" }, set: { fields["segs"] = $0 })).frame(minHeight: 90)
                            .padding(6).background(t.paper, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(t.line))
                        SubText("例如 Warm-up 5 6 km/h 1%  ·  Z2 20 11.5 km/h 2%", size: 10)
                    }
                }
                Button("添加变体") {
                    let v: VariantForm
                    switch variantKind {
                    case "setsReps":
                        var x = form
                        let val = { (k: String, d: String) in num(fields[k] ?? d) }
                        x.sets = val("sets", "3").map { Int($0) }; x.reps = val("reps", "10").map { Int($0) }
                        x.repsMax = val("repsMax", "").map { Int($0) }; x.rir = val("rir", "3").map { Int($0) }
                        x.rirMin = val("rirMin", "").map { Int($0) }; x.restSec = val("rest", "90")
                        x.weightKg = val("w", "0").map { model.weightUnit == .lb ? $0 / TrainFormat.poundsPerKg : $0 }
                        v = .setsReps(x)
                    case "timed": v = .timed(durations: fields["durs"] ?? "", restSec: num(fields["rest"] ?? "30"))
                    default: v = .run(lines: fields["segs"] ?? "")
                    }
                    model.addVariant(c.id, name: variantName, form: v) { variantName = ""; fields = [:]; showAdd = false }
                }.prpButton(t, .light, block: true).accessibilityIdentifier("vf.add")
            }.padding(.top, 8)
        }.font(.system(size: 13, weight: .medium)).tint(t.accent)
    }
}

// MARK: - 历史

/// Date filter of a history tab (训练 and 饮食 each keep their own).
struct HistoryFilterView: View {
    @Binding var range: HistoryRange
    @EnvironmentObject var app: AppModel
    var body: some View {
        let r = range
        VStack(alignment: .leading, spacing: 8) {
            WrapLayout {
                ForEach(HistoryPreset.allCases, id: \.self) { p in
                    ChipButton(label: p.title, selected: r.preset == p, small: true) { range.set(p) }
                        .accessibilityIdentifier("hist.\(p.rawValue)")
                }
                ChipButton(label: "自定义", selected: r.preset == nil, small: true) { range.setCustom() }
            }
            if r.preset == nil {
                HStack {
                    DatePicker("开始日期", selection: Binding(get: { Self.date(r.from) }, set: { range.setFrom(HealthDate.today($0)) }),
                               displayedComponents: .date).labelsHidden()
                    SubText("至")
                    DatePicker("结束日期", selection: Binding(get: { Self.date(r.to) }, set: { range.setTo(HealthDate.today($0)) }),
                               displayedComponents: .date).labelsHidden()
                }
            }
            SubText(r.note, size: 11).accessibilityIdentifier("hist.note")
        }
    }
    static func date(_ s: String) -> Date {
        let p = s.split(separator: "-").compactMap { Int($0) }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? Date()
    }
}

struct StatRow: View {
    let items: [(String, String, String)]
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.0) { k, v, u in
                VStack(alignment: .leading, spacing: 2) {
                    SubText(k, size: 11)
                    HStack(alignment: .firstTextBaseline, spacing: 3) { Text(v).font(.system(size: 22, weight: .semibold)); SubText(u, size: 11) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(app.theme.paper, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

struct TrainingHistoryTab: View {
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        HistoryFilterView(range: $model.trainingRange)
        SubText("✓ done · ✕ skipped（附原因）", size: 10)
        Remote(model, "v1/health/history/training", model.trainingRange.query, as: TrainingHistory.self) { h in
        StatRow(items: [("训练", "\(h.count)", "次"), ("总时长", "\(h.minutes)", "min"), ("每周平均", h.weeklyAverage, "次")])
        Card(theme: t) {
            if h.groups.isEmpty { SubText("这段日期没有完成的训练") }
            ForEach(h.groups, id: \.date) { g in
                HStack { Text(g.date).font(.system(size: 12, weight: .semibold)); Spacer(); SubText(g.count, size: 11) }
                ForEach(g.rows) { r in
                    ListRowButton(action: { model.mineDialog = .session(r.id) }) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(r.title).font(.system(size: 13, weight: .semibold))
                            SubText(r.time, size: 11)
                            FlexibleTags(tags: r.tags)
                            ForEach(r.runLines, id: \.self) { SubText($0, size: 10) }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) { Text(r.minutes).font(.system(size: 16, weight: .semibold)); SubText("min", size: 10) }
                    }.accessibilityIdentifier("hist.row.\(r.id)")
                }
            }
        }
        }
    }
}

struct FlexibleTags: View {
    let tags: [HistoryTag]
    @EnvironmentObject var app: AppModel
    var body: some View {
        WrapLayout(spacing: 4, lineSpacing: 4) {
            ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
                Text(tag.text).font(.system(size: 10)).lineLimit(2).padding(.horizontal, 7).padding(.vertical, 3)
                    .background(tag.status == .done ? app.theme.lime : tag.status == .skipped ? HealthColors.skipBG : app.theme.soft,
                                in: RoundedRectangle(cornerRadius: 6))
                    .foregroundStyle(tag.status == .done ? app.theme.accent : tag.status == .skipped ? HealthColors.skipFG : app.theme.muted)
            }
        }
    }
}

struct SessionDetailDialog: View {
    @ObservedObject var model: HealthController
    let id: String
    @EnvironmentObject var app: AppModel
    @State private var askDelete = false
    var body: some View {
        if let se = model.state.session(id), se.status == .done, se.type != .yoga {
            Remote(model, "v1/health/sessions/\(id)/detail", as: Editable<TrainingDetail>.self) { training($0.value, canEdit: $0.canEdit) }
        } else {
            Remote(model, "v1/health/history/sessions/\(id)", as: Editable<SessionDetail>.self) { plain($0.value, canEdit: $0.canEdit) }
        }
    }

    /// mock v7 §6b H1–H3: date block, four numbers, a card per exercise, the actions at the bottom.
    func training(_ d: TrainingDetail, canEdit: Bool) -> some View {
        let t = app.theme
        return DimDialog(theme: t, alwaysScroll: true) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    Text(d.day).font(.system(size: 22, weight: .bold))
                    Text(d.month).font(.system(size: 9)); Text(d.weekday).font(.system(size: 9))
                }.frame(width: 54).padding(.vertical, 6).background(t.ink, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(t.paper)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(d.tag).font(.system(size: 10, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 2).background(t.lime, in: Capsule())
                        if let f = d.feel { SubText(["轻松", "适中", "吃力"][[Feel.easy, .steady, .hard].firstIndex(of: f) ?? 0], size: 10) }
                    }
                    Text(d.title).font(.system(size: 19, weight: .bold))
                    SubText(d.time, size: 11)
                }
                Spacer()
                Button("✕") { model.mineDialog = nil }.foregroundStyle(t.muted).accessibilityIdentifier("hist.close")
            }
            HStack(spacing: 6) {
                ForEach(d.stats, id: \.label) { st in
                    VStack(spacing: 1) {
                        Text(st.value).font(.system(size: 15, weight: .semibold).monospacedDigit())
                        Text(st.label).font(.system(size: 9)).foregroundStyle(t.muted)
                    }.frame(maxWidth: .infinity).padding(.vertical, 8).background(t.soft, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            ForEach(d.cards) { c in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.name).font(.system(size: 14, weight: .semibold))
                            Text(c.variant).font(.system(size: 11)).foregroundStyle(t.muted).padding(.horizontal, 8).padding(.vertical, 2).background(t.soft, in: Capsule())
                        }
                        Spacer()
                        if let total = c.total { SubText(total, size: 11) }
                    }
                    if let r = c.skipReason { SubText("跳过 · \(r)", size: 12).foregroundStyle(HealthColors.warn) }
                    if !c.chips.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 5) {
                            ForEach(Array(c.chips.enumerated()), id: \.offset) { i, ch in
                                VStack(spacing: 0) {
                                    Text("\(i + 1)").font(.system(size: 8)).foregroundStyle(t.muted)
                                    Text(ch.text).font(.system(size: 11, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                                }.frame(maxWidth: .infinity).padding(.vertical, 5).background(ch.best ? t.lime : t.soft, in: RoundedRectangle(cornerRadius: 9))
                            }
                        }
                    }
                    if c.skipReason == nil && !c.rounds.isEmpty {
                        ForEach(c.rounds, id: \.tag) { r in
                            HStack(spacing: 5) {
                                Text(r.tag).font(.system(size: 10, weight: .bold)).frame(width: 30, height: 24).background(t.accent, in: RoundedRectangle(cornerRadius: 7)).foregroundStyle(t.paper)
                                ForEach(Array(r.chips.enumerated()), id: \.offset) { _, x in
                                    Text(x).font(.system(size: 11).monospacedDigit()).frame(maxWidth: .infinity, minHeight: 24).background(t.soft, in: RoundedRectangle(cornerRadius: 7))
                                }
                            }
                        }
                    }
                    if let run = c.run { LastRunCard(v: run, nowSec: nil, heading: "跑步") }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(t.paper, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(t.line))
            }
            HStack(spacing: 6) {
                if canEdit { action("✎", "编辑", id: "hist.edit") { model.editRecord(id) } }
                action("⧉", "存为训练", primary: true, id: "hist.saveTemplate") { model.mineDialog = nil; model.openSaveFlow(id, step: .template) }
                action("⇄", "存变体", id: "hist.saveVariants") { model.mineDialog = nil; model.openSaveFlow(id, step: .pick) }
                Menu {
                    Button("删除记录（恢复为 planned）", role: .destructive) { askDelete = true }
                } label: {
                    VStack(spacing: 2) { Text("⋯").font(.system(size: 16)); Text("更多").font(.system(size: 11, weight: .semibold)) }
                        .frame(maxWidth: .infinity, minHeight: 50).background(t.soft, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(t.ink)
                }.accessibilityIdentifier("hist.more")
            }
            .confirmationDialog("删除这次记录？", isPresented: $askDelete, titleVisibility: .visible) {
                Button("删除（恢复为 planned）", role: .destructive) { model.deleteRecord(id) }.accessibilityIdentifier("hist.delete")
            }
        }
    }

    func action(_ icon: String, _ label: String, primary: Bool = false, id: String, _ run: @escaping () -> Void) -> some View {
        let t = app.theme
        return Button(action: run) {
            VStack(spacing: 2) { Text(icon).font(.system(size: 16)); Text(label).font(.system(size: 11, weight: .semibold)) }
                .frame(maxWidth: .infinity, minHeight: 50).background(primary ? t.accent : t.soft, in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(primary ? t.paper : t.ink)
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }

    func plain(_ d: SessionDetail, canEdit: Bool) -> some View {
        DimDialog(theme: app.theme, alwaysScroll: true) {
            HStack { Text(d.title).font(.system(size: 20, weight: .semibold)); Spacer(); StatusPill(text: d.badge, style: .planned) }
            SubText(d.subtitle, size: 12)
            ForEach(d.sections, id: \.title) { s in
                RoundHeader(text: s.title)
                ForEach(Array(s.rows.enumerated()), id: \.offset) { _, r in DetailRow(left: r.left, right: r.right) }
            }
            HStack {
                ConfirmLink(label: "删除记录", confirm: "确认删除（恢复为 planned）") { model.deleteRecord(id) }.accessibilityIdentifier("hist.delete")
                Spacer()
                if canEdit {
                    Button("编辑记录") { model.editRecord(id) }.prpButton(app.theme, .ghost).accessibilityIdentifier("hist.edit")
                }
                Button("Done") { model.mineDialog = nil }.prpButton(app.theme)
            }.padding(.top, 8)
        }
    }
}

struct MealHistoryTab: View {
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var body: some View {
        HistoryFilterView(range: $model.mealRange)
        Remote(model, "v1/health/history/meals", model.mealRange.query, as: MealHistoryPage.self) { h in
        StatRow(items: [("日均", h.averageKcal, "kcal"), ("日均蛋白", h.averageProtein, "g"), ("有记录", h.loggedDays, "天")])
        if h.weeks.isEmpty { Card(theme: app.theme) { SubText("这段日期没有 Log 过的餐") } }
        // mock v7 §6b H2b: by week, each with 「保存这一周」 (from its Sunday on)
        ForEach(h.weeks, id: \.monday) { w in
            let monday = w.monday, rows = w.rows
            HStack {
                Text(w.title).font(.system(size: 13, weight: .semibold))
                Spacer()
                if w.canSave {
                    Button("保存这一周") { model.openWeekSave(monday) }.prpButton(app.theme, .ghost, small: true).accessibilityIdentifier("mealHist.saveWeek.\(monday)")
                }
            }
        Card(theme: app.theme) {
            ForEach(rows) { r in
                ListRowButton(action: { model.mineDialog = .mealDay(r.date) }) {
                    VStack(alignment: .leading, spacing: 2) { Text(r.title).font(.system(size: 13, weight: .semibold)); SubText(r.detail, size: 11) }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) { Text(r.kcal).font(.system(size: 16, weight: .semibold)); SubText(r.share, size: 10) }
                }
            }
        }
        }
        }
        SubText("日均只计有记录的天；Diet 日历只显示近 2 周", size: 10)
    }
}

struct MealDayDialog: View {
    @ObservedObject var model: HealthController
    let date: String
    @EnvironmentObject var app: AppModel
    /// mock v7 §6b H4–H5: big date, kcal / target with a bar, P · C · F against their targets, the meals on a time line
    /// (each can be saved), 「保存这一天…」.
    var body: some View {
        Remote(model, "v1/health/days/\(date)/diet", as: DayTotals.self) { d in content(total: d.logged, target: d.target?.macro) }
    }

    @ViewBuilder func content(total: Macro, target: Macro?) -> some View {
        let t = app.theme, s = model.state
        let meals = s.meals.filter { $0.date == date && $0.isLogged }.sorted { ($0.logged?.loggedAt ?? "") < ($1.logged?.loggedAt ?? "") }
        let p = date.split(separator: "-").compactMap { Int($0) }
        DimDialog(theme: t, alwaysScroll: true) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    Text("\(p[2])").font(.system(size: 22, weight: .bold)); Text("\(p[1])月").font(.system(size: 9))
                    Text(["周一", "周二", "周三", "周四", "周五", "周六", "周日"][HealthDate.weekday(date) - 1]).font(.system(size: 9))
                }.frame(width: 54).padding(.vertical, 6).background(t.ink, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(t.paper)
                VStack(alignment: .leading, spacing: 5) {
                    (Text("\(Int(total.kcal.rounded()))").font(.system(size: 19, weight: .bold))
                     + Text(target.map { " / \(Int($0.kcal.rounded())) kcal" } ?? " kcal").font(.system(size: 12)).foregroundColor(t.muted))
                    if let target, target.kcal > 0 {
                        GeometryReader { g in Capsule().fill(t.soft).overlay(alignment: .leading) { Capsule().fill(t.accent).frame(width: g.size.width * min(1, total.kcal / target.kcal)) } }.frame(height: 7)
                    }
                    SubText("\(meals.count) 餐 Logged" + (target.map { $0.kcal > total.kcal ? " · 差 \(Int(($0.kcal - total.kcal).rounded())) kcal" : "" } ?? ""), size: 11)
                }
                Spacer()
                Button("✕") { model.mineDialog = nil }.foregroundStyle(t.muted)
            }
            HStack(spacing: 6) {
                macroBox("蛋白质", total.protein, target?.protein, Color(red: 0.49, green: 0.60, blue: 0.42), t)
                macroBox("碳水", total.carb, target?.carb, Color(red: 0.84, green: 0.68, blue: 0.33), t)
                macroBox("脂肪", total.fat, target?.fat, Color(red: 0.79, green: 0.54, blue: 0.42), t)
            }
            ForEach(meals) { m in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(t.accent).frame(width: 10, height: 10).padding(.top, 16)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(s.mealName(m.mealSession)).font(.system(size: 14, weight: .semibold))
                            SubText(model.format.clock(m.logged?.loggedAt), size: 10)
                            Spacer()
                            Text("\(Int((m.logged?.macro.kcal ?? 0).rounded()))").font(.system(size: 14, weight: .bold)) + Text(" kcal").font(.system(size: 10)).foregroundColor(t.muted)
                            Button("⧉") { model.mineDialog = nil; model.openMealSave(date, m.mealSession) }.font(.system(size: 13))
                                .frame(width: 26, height: 26).background(t.lime, in: RoundedRectangle(cornerRadius: 8)).foregroundStyle(t.accent)
                                .accessibilityLabel("存这一餐").accessibilityIdentifier("mealDay.save.\(m.mealSession.rawValue)")
                        }
                        WrapLayout(spacing: 4, lineSpacing: 4) {
                            ForEach(Array((m.logged?.items ?? []).enumerated()), id: \.offset) { _, it in
                                let g = s.ingredient(it.ingredientId)
                                Text("\(g?.name ?? it.ingredientId) \(DietFormat.qty(it.qty))\(it.qty == nil ? "" : " " + DietFormat.unit(g?.unit.kind ?? .per100g))")
                                    .font(.system(size: 10)).padding(.horizontal, 8).padding(.vertical, 3).background(t.soft, in: Capsule())
                            }
                        }
                    }.padding(10).background(t.paper, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(t.line))
                }
            }
            HStack(spacing: 8) {
                Button("Done") { model.mineDialog = nil }.prpButton(t, .ghost)
                Button("⧉ 保存这一天…") { model.mineDialog = nil; model.openDaySave(date) }.prpButton(t, block: true).accessibilityIdentifier("mealDay.saveDay")
            }.padding(.top, 6)
        }
    }

    func macroBox(_ name: String, _ v: Double, _ target: Double?, _ c: Color, _ t: Theme) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            SubText(name, size: 9)
            Text("\(Int(v.rounded()))").font(.system(size: 14, weight: .semibold)) + Text(target.map { " / \(Int($0.rounded())) g" } ?? " g").font(.system(size: 9)).foregroundColor(t.muted)
            GeometryReader { g in Capsule().fill(t.paper).overlay(alignment: .leading) { Capsule().fill(c).frame(width: g.size.width * min(1, v / max(1, target ?? v))) } }.frame(height: 4)
        }.padding(8).frame(maxWidth: .infinity, alignment: .leading).background(t.soft, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - 食物

struct FoodsTab: View {
    @ObservedObject var model: HealthController
    @State private var query = ""
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    static let tagName: [MacroTag: String] = [.carb: "碳水", .protein: "蛋白质", .fat: "脂肪"]
    var body: some View {
        let label = model.foodCategory == .supplement ? "补剂" : "食物"
        let query = [URLQueryItem(name: "category", value: model.foodCategory.rawValue)]
            + (model.foodCategory == .food ? model.foodTag.map { [URLQueryItem(name: "tag", value: $0.rawValue)] } ?? [] : [])
            + (self.query.isEmpty ? [] : [URLQueryItem(name: "q", value: self.query)])
        Remote(model, "v1/health/foods", query, as: FoodList.self) { list in
        let n = list.counts, rows = list.rows
        HStack(spacing: 6) {
            ChipButton(label: "食物 · \(n.food)", selected: model.foodCategory == .food, small: true) { model.foodCategory = .food }
            ChipButton(label: "补剂 · \(n.supplement)", selected: model.foodCategory == .supplement, small: true) { model.foodCategory = .supplement }
        }
        if model.foodCategory == .food {
            HStack(spacing: 6) {
                ForEach([(nil, "全部 · \(n.food)"), (MacroTag.carb, "碳水 · \(n.carb)"), (.protein, "蛋白质 · \(n.protein)"), (.fat, "脂肪 · \(n.fat)")], id: \.1) { k, title in
                    ChipButton(label: title, selected: model.foodTag == k, small: true) { model.foodTag = k }
                }
            }
        }
        HStack(spacing: 10) {
            SearchField(placeholder: "搜索\(label)", text: $query)
            Button("＋ \(label)") { model.mineDialog = .food(nil) }.prpButton(t, .ghost, small: true).accessibilityIdentifier("food.new")
        }
        Card(theme: t) {
            if rows.isEmpty { SubText("暂无\(label)") }
            ForEach(rows) { r in
                ListRowButton(action: { model.mineDialog = .food(r.id) }) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(r.name).font(.system(size: 13, weight: .semibold))
                            ForEach(r.tags, id: \.self) { tg in TagLabel(text: Self.tagName[tg]!, tag: tg) }
                            if r.custom { TagLabel(text: "自定义", tag: nil) }
                        }
                        SubText(r.detail, size: 11)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) { Text(r.kcal).font(.system(size: 15, weight: .semibold)); SubText("kcal", size: 10) }
                }.accessibilityIdentifier("food.row.\(r.id)")
            }
        }
        }
    }
}

struct TagLabel: View {
    let text: String
    let tag: MacroTag?
    @EnvironmentObject var app: AppModel
    var body: some View {
        let (bg, fg): (Color, Color) = switch tag {
        case .carb?: (HealthColors.carbBG, HealthColors.carbFG)
        case .fat?: (HealthColors.fatBG, HealthColors.fatFG)
        case .protein?: (app.theme.lime, app.theme.accent)
        case nil: (app.theme.soft, app.theme.muted)
        }
        Text(text).font(.system(size: 9, weight: .medium)).padding(.horizontal, 5).padding(.vertical, 2).background(bg, in: RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(fg)
    }
}

struct FoodDialog: View {
    @ObservedObject var model: HealthController
    let id: String?
    @State private var d = FoodDraft(id: nil, name: "", category: .food, unit: .per100g, protein: nil, carb: nil, fat: nil, tags: [])
    @State private var p = ""
    @State private var c = ""
    @State private var f = ""
    @State private var loaded = false
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    var body: some View {
        let editable = id.map(MineRules.isCustom) ?? true
        let live = FoodDraft(id: d.id, name: d.name, category: d.category, unit: d.unit, protein: num(p), carb: num(c), fat: num(f), tags: d.tags)
        DimDialog(theme: t, alwaysScroll: true) {
            HStack {
                Text(id == nil ? (d.category == .supplement ? "新补剂" : "新食物") : d.name).font(.system(size: 20, weight: .semibold))
                Spacer()
                StatusPill(text: (id == nil ? "New" : editable ? "自定义" : "内置") + " · " + (d.category == .supplement ? "补剂" : "食物"), style: .planned)
            }
            Group {
                VStack(alignment: .leading, spacing: 5) {
                    SubText("类型", size: 11)
                    Segmented(theme: t, options: [(IngredientCategory.food, "食物"), (.supplement, "补剂")], selection: $d.category)
                }
                FieldBox(label: "名称", text: $d.name, id: "food.name")
                VStack(alignment: .leading, spacing: 5) {
                    SubText("单位", size: 11)
                    Segmented(theme: t, options: UnitKind.allCases.map { ($0, $0.label) }, selection: $d.unit)
                }
                HStack(spacing: 8) {
                    FieldBox(label: "蛋白质 g", text: $p, keyboard: .decimalPad, id: "food.p")
                    FieldBox(label: "碳水 g", text: $c, keyboard: .decimalPad, id: "food.c")
                    FieldBox(label: "脂肪 g", text: $f, keyboard: .decimalPad, id: "food.f")
                }
                SubText("每 \(d.unit.label) · 热量 \(live.kcal.map { NumberText.plain($0) } ?? "—") kcal（按 P×4 + C×4 + F×9）", size: 11)
                    .accessibilityIdentifier("food.kcal")
                if d.category == .food {
                    VStack(alignment: .leading, spacing: 5) {
                        SubText("营养标签（可多选，不选则按热量占比自动判断）", size: 11)
                        HStack(spacing: 6) {
                            ForEach([MacroTag.carb, .protein, .fat], id: \.self) { tg in
                                ChipButton(label: FoodsTab.tagName[tg]!, selected: d.tags.contains(tg), small: true) {
                                    if let i = d.tags.firstIndex(of: tg) { d.tags.remove(at: i) } else { d.tags.append(tg) }
                                }
                            }
                        }
                    }
                }
            }.disabled(!editable)
            if !editable { SubText("内置食物仅供查看，可新建自定义食物。", size: 12) }
            HStack {
                if let id, editable {
                    Button("删除") { model.deleteFood(id) { model.mineDialog = nil } }.font(.system(size: 13)).foregroundStyle(HealthColors.warn)
                }
                Spacer()
                Button(editable ? "Cancel" : "Done") { model.mineDialog = nil }.prpButton(t, .ghost)
                if editable {
                    Button("Save") {
                        model.saveFood(live) { model.foodCategory = live.category; model.mineDialog = nil }
                    }.prpButton(t).accessibilityIdentifier("food.save")
                }
            }.padding(.top, 8)
        }.onAppear {
            guard !loaded else { return }
            loaded = true
            if let g = id.flatMap({ model.state.ingredient($0) }) {
                d = FoodDraft(ingredient: g); p = numText(g.macro.protein); c = numText(g.macro.carb); f = numText(g.macro.fat)
            } else {
                d.category = model.foodCategory; d.unit = model.foodCategory == .supplement ? .piece : .per100g
            }
        }
    }
}

// MARK: - 目标

struct MacroFields: View {
    @Binding var values: [String]          // kcal, P, C, F
    let prefix: String
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(Array(["kcal", "蛋白质 g", "碳水 g", "脂肪 g"].enumerated()), id: \.offset) { i, label in
                FieldBox(label: label, text: $values[i], keyboard: .decimalPad, id: "\(prefix).\(i)")
            }
        }
    }
    static func input(_ v: [String]) -> MacroInput { MacroInput(kcal: num(v[0]), protein: num(v[1]), carb: num(v[2]), fat: num(v[3])) }
    static func values(_ m: Macro?) -> [String] { m.map { [$0.kcal, $0.protein, $0.carb, $0.fat].map { NumberText.plain(($0 * 10).rounded() / 10) } } ?? ["", "", "", ""] }
}

struct SplitBar: View {
    @ObservedObject var model: HealthController
    let macro: Macro
    @EnvironmentObject var app: AppModel
    var body: some View {
        RemoteCompute(model, "v1/health/targets/preview",
                      MacroInput(kcal: macro.kcal, protein: macro.protein, carb: macro.carb, fat: macro.fat), as: TargetPreview.self) { p in
            if let parts = p?.split { bar(parts) }
        }
    }

    func bar(_ parts: [SplitPart]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                HStack(spacing: 0) {
                    ForEach(parts, id: \.text) { p in
                        Rectangle().fill(p.tag == .protein ? app.theme.accent : p.tag == .carb ? HealthColors.carbBar : HealthColors.fatBar)
                            .frame(width: g.size.width * p.share)
                    }
                }
            }.frame(height: 8).clipShape(Capsule())
            HStack { ForEach(parts, id: \.text) { SubText($0.text, size: 10); Spacer() } }
        }
    }
}

struct GoalsTab: View {
    @ObservedObject var model: HealthController
    @State private var values = ["", "", "", ""]
    @State private var loaded = false
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let total = model.state.macroTarget?.macro
        Card(theme: t) {
            HStack { Text("总设定").font(.system(size: 17, weight: .semibold)); Spacer(); SubText(total == nil ? "尚未设定" : "默认每日") }
            SubText("没有单独设定的日子都用这一组", size: 11)
            MacroFields(values: $values, prefix: "goal")
            TargetHint(model: model, values: values).accessibilityIdentifier("goal.hint")
            if let total { SplitBar(model: model, macro: total) }
            Button("保存总设定") { model.saveTotalTarget(MacroFields.input(values)) }.prpButton(t, block: true).accessibilityIdentifier("goal.save")
        }
        .onAppear { if !loaded { loaded = true; values = MacroFields.values(total) } }
        HStack {
            Text("每日设定").font(.system(size: 17, weight: .semibold)); Spacer()
            Remote(model, "v1/health/targets/week", [URLQueryItem(name: "start", value: model.goalWeek)], as: TargetWeek.self) {
                SubText("\($0.ownDays) 天单独设定")
            }
        }.padding(.top, 8)
        WeekNav(start: model.goalWeek, showsRange: model.goalWeek == HealthDate.monday(of: model.today),
                prev: { model.shiftGoalWeek(-7) }, next: { model.shiftGoalWeek(7) }, toToday: { model.goalWeek = HealthDate.monday(of: model.today) })
        MacroWeekTable(model: model).id(model.goalWeek + "\(model.state.dayTargets.count)\(model.state.macroTarget?.macro.kcal ?? 0)")
        SubText("某天的目标 = 当天单独设定，否则用总设定（灰色）。点日期可以写备注。", size: 10)
    }
}

struct DayGoalDialog: View {
    @ObservedObject var model: HealthController
    let date: String
    @State private var values = ["", "", "", ""]
    @State private var note = ""
    @State private var loaded = false
    @EnvironmentObject var app: AppModel
    var body: some View {
        let own = model.state.dayTargets.first { $0.date == date }
        DimDialog(theme: app.theme, alwaysScroll: true) {
            HStack { Text("\(HealthDate.short(date)) 的目标").font(.system(size: 20, weight: .semibold)); Spacer()
                StatusPill(text: own == nil ? "默认" : "单独设定", style: .planned) }
            SubText("只影响这一天；留作默认则跟随总设定", size: 12)
            MacroFields(values: $values, prefix: "dg")
            TargetHint(model: model, values: values)
            FieldBox(label: "备注（可选）", text: $note, placeholder: "例如 训练日 / 休息日", id: "dg.note")
            HStack {
                if own != nil { Button("恢复默认") { model.clearDayTarget(date) }.font(.system(size: 13)).foregroundStyle(HealthColors.warn) }
                Spacer()
                Button("Cancel") { model.mineDialog = nil }.prpButton(app.theme, .ghost)
                Button("Save") { model.saveDayTarget(date, MacroFields.input(values), note: note) { model.mineDialog = nil } }
                    .prpButton(app.theme).accessibilityIdentifier("dg.save")
            }.padding(.top, 8)
        }.onAppear {
            guard !loaded else { return }
            loaded = true
            values = MacroFields.values(own?.macro ?? model.state.macroTarget?.macro)
            note = own?.note ?? ""
        }
    }
}

struct MineDialogHost: View {
    @ObservedObject var model: HealthController
    let dialog: MineDialog
    @EnvironmentObject var app: AppModel
    var body: some View {
        switch dialog {
        case .category(let id): CategoryDialog(model: model, id: id).id(id ?? "new")
        case .superset(let id):
            Remote(model, "v1/health/supersets/\(id)", as: SupersetEdit.self) { e in
                SupersetEditorDialog(model: model, draft: e.draft, uses: e.uses, recorded: e.recorded).id(id)
            }
        case .deleteCategory(let id):
            let c = model.state.category(id), n = model.state.exercises.filter { $0.categoryId == id }.count
            DimDialog(theme: app.theme) {
                Text("删除「\(c?.name ?? "")」？").font(.system(size: 20, weight: .semibold))
                Text("连同 \(n) 个变体一起删除。").font(.system(size: 13))
                HStack {
                    Spacer()
                    Button("Cancel") { model.mineDialog = .category(id) }.prpButton(app.theme, .ghost)
                    Button("Delete") { model.deleteCategory(id) }
                        .prpButton(app.theme, .danger)
                }.padding(.top, 8)
            }
        case .session(let id): SessionDetailDialog(model: model, id: id)
        case .mealDay(let d): MealDayDialog(model: model, date: d)
        case .food(let id): FoodDialog(model: model, id: id).id(id ?? "new")
        case .dayGoal(let d): DayGoalDialog(model: model, date: d).id(d)
        }
    }
}

/// mock v7 §7: the week on one table — kcal, P, C, F per day (grey = the total), one save; save the week by name;
/// saved weeks as cards (name, average, 7 bars) to add to this week.
struct MacroWeekTable: View {
    @ObservedObject var model: HealthController
    @State private var draft: MacroWeekDraft?
    @State private var askName = false
    @State private var name = ""
    @EnvironmentObject var app: AppModel
    var preview: String { "v1/health/macro-weeks/\(model.goalWeek)/preview" }

    var body: some View {
        if let d = draft { content(d) } else {
            ProgressView().frame(maxWidth: .infinity).padding(8)
                .task { draft = await model.read("v1/health/macro-weeks/\(model.goalWeek)") }
        }
    }

    /// 全部用总设定 / 周一复制到其他天: the backend changes the draft.
    func apply(_ action: String, _ d: MacroWeekDraft) {
        Task {
            guard let b = try? API.body(MacroWeekPreviewInput(draft: d, action: action)) else { return }
            if let r: MacroWeekPreviewResult = await model.computed(preview, b) { draft = r.draft }
        }
    }

    @ViewBuilder func content(_ d: MacroWeekDraft) -> some View {
        let t = app.theme, total = model.state.macroTarget.map { [$0.macro.kcal, $0.macro.protein, $0.macro.carb, $0.macro.fat].map { "\(Int($0.rounded()))" } }
        RemoteCompute(model, preview, MacroWeekPreviewInput(draft: d, action: nil), as: MacroWeekPreviewResult.self) { p in
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                Text("").frame(width: 50)
                ForEach(["kcal", "P", "C", "F"], id: \.self) { Text($0).font(.system(size: 10, weight: .semibold)).foregroundStyle(t.muted).frame(maxWidth: .infinity) }
            }
            ForEach(Array(d.rows.enumerated()), id: \.element.date) { i, r in
                HStack(spacing: 5) {
                    Button { model.mineDialog = .dayGoal(r.date) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(r.label).font(.system(size: 12, weight: .semibold)).foregroundStyle(t.ink)
                            if r.date == model.today { Text("今天").font(.system(size: 8)).foregroundStyle(t.accent) }
                        }.frame(width: 50, alignment: .leading)
                    }.buttonStyle(.plain).accessibilityIdentifier("goal.day.\(r.date)")
                    ForEach(0..<4, id: \.self) { k in
                        TextField("", text: Binding(get: { (draft ?? d).rows[i].values[k] }, set: { v in
                            var x = draft ?? d; x.rows[i].values[k] = v; draft = x
                        }))
                        .keyboardType(.numberPad).multilineTextAlignment(.center).font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(total == r.values ? t.muted : t.ink)
                        .frame(maxWidth: .infinity, minHeight: 32).background(total == r.values ? t.soft.opacity(0.5) : t.soft, in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityIdentifier("goal.cell.\(i).\(k)")
                    }
                }
                if let ws = p?.warnings, i < ws.count, let w = ws[i] {
                    SubText("\(r.label)：\(w)，和 kcal 差太多", size: 10).foregroundStyle(HealthColors.warn)
                }
            }
        }.padding(12).background(t.paper, in: RoundedRectangle(cornerRadius: 18))
        }
        HStack(spacing: 6) {
            Button("全部用总设定") { apply("useTotal", d) }.prpButton(t, .ghost, small: true)
            Button("周一复制到其他天") { apply("copyMonday", d) }.prpButton(t, .ghost, small: true)
            Spacer()
        }
        HStack {
            Button("保存这一周为…") { name = ""; askName = true }.prpButton(t, .ghost).accessibilityIdentifier("goal.saveTemplate")
            Spacer()
            Button("保存") { model.saveMacroWeek(d) { draft = nil } }.prpButton(t)
                .accessibilityIdentifier("goal.saveWeek")
        }
        if askName {
            HStack(spacing: 8) {
                TextField("名字，例如 减脂周", text: $name).font(.system(size: 14)).padding(.horizontal, 10).frame(minHeight: 38)
                    .background(t.paper, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(t.line))
                    .accessibilityIdentifier("goal.templateName")
                Button("取消") { askName = false }.font(.system(size: 13)).foregroundStyle(t.muted)
                Button("存") {
                    model.saveMacroWeekTemplate(d, name: name) { askName = false }
                }.prpButton(t, small: true).accessibilityIdentifier("goal.templateSave")
            }
        }
        let cards = model.templatesPage?.macroWeekCards ?? []
        if !cards.isEmpty {
            SubText("保存过的周", size: 11)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(cards) { c in
                        Button { model.askApply(.macroWeek(c.id, model.goalWeek)) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack { Text(c.name).font(.system(size: 13, weight: .bold)).lineLimit(1); Spacer()
                                    Text("＋").frame(width: 24, height: 24).background(t.accent, in: Circle()).foregroundStyle(t.paper) }
                                SubText(c.average, size: 10)
                                HStack(alignment: .bottom, spacing: 4) {
                                    ForEach(Array(c.bars.enumerated()), id: \.offset) { _, b in
                                        RoundedRectangle(cornerRadius: 3).fill(t.lime).frame(height: max(4, 40 * b))
                                    }
                                }.frame(height: 40)
                                HStack(spacing: 4) { ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { Text($0).font(.system(size: 8)).foregroundStyle(t.muted).frame(maxWidth: .infinity) } }
                            }.padding(12).frame(width: 170).background(t.paper, in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).stroke(t.line))
                        }.buttonStyle(.plain).foregroundStyle(t.ink).accessibilityIdentifier("goal.tpl.\(c.id)")
                    }
                }
            }
        }
    }
}

/// mock v7 §9: Mine → 模板 — saved trainings, meals / days / weeks and calorie weeks; 「改」 opens them, delete in two taps.
struct TemplatesTab: View {
    @ObservedObject var model: HealthController
    @State private var kind = 0
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, r = model.templatesPage?.rows ?? .empty
        Segmented(theme: t, options: [(0, "训练 · \(r.training.count)"), (1, "饮食 · \(r.meals.count + r.days.count + r.weeks.count)"), (2, "热量 · \(r.macroWeeks.count)")],
                  selection: $kind).accessibilityIdentifier("tpl.kinds")
        switch kind {
        case 0: group("", r.training, t) { id in model.openSessionTemplate(id) }
        case 1:
            group("单餐", r.meals, t) { id in model.openDietTemplate(id) }
            group("一天", r.days, t) { id in model.openDietTemplate(id) }
            group("一周", r.weeks, t) { id in model.openDietTemplate(id) }
        default: group("", r.macroWeeks, t) { id in model.templateEdit = .macroWeek(id) }
        }
        SubText("训练结束、Diet「保存…」、饮食历史、目标页里存的计划都在这里。", size: 10)
    }

    @ViewBuilder func group(_ title: String, _ rows: [TemplateRow], _ t: Theme, open: @escaping (String) -> Void) -> some View {
        if !title.isEmpty { Text(title).font(.system(size: 13, weight: .semibold)).padding(.top, 4) }
        Card(theme: t) {
            if rows.isEmpty { SubText("还没有保存的") }
            ForEach(rows) { row in
                ListRowButton(action: { open(row.id) }) {
                    VStack(alignment: .leading, spacing: 2) { Text(row.name).font(.system(size: 14, weight: .semibold)); SubText(row.detail, size: 11) }
                    Spacer()
                    Text("改").font(.system(size: 13)).foregroundStyle(t.accent)
                }.accessibilityIdentifier("tpl.row.\(row.id)")
            }
        }
    }
}

/// 「改」 a saved plan: a training (name, length, start, items), a meal / day / week (the diet editor) or a calorie week
/// (its name); delete in two taps.
struct TemplateEditSheet: View {
    @ObservedObject var model: HealthController
    @State private var armed = false
    @State private var name = ""
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch model.templateEdit {
                case .session(let d)?: SessionTemplateEditor(model: model, draft: d)
                case .diet(let d)?:
                    DietDraftEditor(model: model, draft: d, canBack: false) { x in
                        model.saveDietTemplate(x)
                    }
                case .macroWeek(let id)?:
                    HStack { Spacer(); Button("关闭") { model.templateEdit = nil }.font(.system(size: 13)).foregroundStyle(t.accent) }
                    FieldBox(label: "名字", text: $name, id: "tplEdit.name")
                    Button("保存") { model.renameMacroWeekTemplate(id, name) }
                        .prpButton(t, block: true)
                        .onAppear { name = model.state.macroWeekTemplates.first { $0.id == id }?.name ?? "" }
                case nil: EmptyView()
                }
                Button(armed ? "确认删除？" : "删除这个") {
                    guard armed else { armed = true; return }
                    if let e = model.templateEdit { model.deleteTemplate(e) }
                }.font(.system(size: 14)).foregroundStyle(HealthColors.warn).frame(maxWidth: .infinity).accessibilityIdentifier("tplEdit.delete")
            }.padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(t.background.ignoresSafeArea())
    }
}

/// A saved training as typed: name, length, start, the items (remove, move up).
struct SessionTemplateEditor: View {
    @ObservedObject var model: HealthController
    @State var draft: SessionTemplateDraft
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, s = model.state
        HStack { Spacer(); Button("关闭") { model.templateEdit = nil }.font(.system(size: 13)).foregroundStyle(t.accent) }
        TextField("名字", text: $draft.name).font(.system(size: 22, weight: .bold)).accessibilityIdentifier("tplEdit.name")
        HStack(spacing: 8) {
            FieldBox(label: "计划时长 min", text: $draft.plannedMin, keyboard: .numberPad, id: "tplEdit.minutes")
            FieldBox(label: "开始时间", text: $draft.plannedStart, keyboard: .numbersAndPunctuation, id: "tplEdit.start")
        }
        ForEach(Array(draft.items.enumerated()), id: \.offset) { i, it in
            HStack(spacing: 10) {
                Text("\(i + 1)").font(.system(size: 11, weight: .bold)).frame(width: 22, height: 22).background(t.soft, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    if let e = it.exerciseId, let x = s.exercise(e) {
                        Text(s.category(x.categoryId)?.name ?? "").font(.system(size: 13, weight: .semibold)); SubText(x.name, size: 11)
                    } else if let id = it.supersetId, let ss = s.superset(id) {
                        Text("超级组").font(.system(size: 13, weight: .semibold)); SubText(ss.name, size: 11)
                    } else { SubText("已删除", size: 12) }
                }
                Spacer()
                Button("↑") { draft.items.swapAt(i, i - 1) }.disabled(i == 0).foregroundStyle(t.muted)
                Button("×") { draft.items.remove(at: i) }.foregroundStyle(HealthColors.warn)
            }.padding(10).background(t.paper, in: RoundedRectangle(cornerRadius: 12))
        }
        Button("保存") {
            model.saveSessionTemplate(draft) { model.templateEdit = nil }
        }.prpButton(t, block: true).accessibilityIdentifier("tplEdit.save")
    }
}
