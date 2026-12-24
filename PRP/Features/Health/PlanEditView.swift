import SwiftUI
import CloudCore
import HealthModel
import HealthDomain

// 训练计划：新建 / 编辑 / 删除 (docs/mocks/PRP_UI_Mock_v3_Edit.html §2). Rules: PlanEditRules / MineRules.

private let typeNames: [(CategoryType, String)] = [(.weight, "力量"), (.yoga, "瑜伽"), (.run, "跑步")]

/// 「＋ 训练」: a new session on the selected day, then its editor.
struct NewSessionDialog: View {
    @ObservedObject var model: HealthController
    let date: String
    @State private var type = CategoryType.weight
    @State private var title = ""
    @State private var start = ""
    @State private var minutes = ""
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        let n = model.state.sessions.filter { $0.date == date }.count
        DimDialog(theme: t, alwaysScroll: true) {
            HStack { Text("新建训练").font(.system(size: 20, weight: .semibold)); Spacer()
                Button("取消") { model.newSessionDate = nil }.font(.system(size: 13)) }
            DetailRow(left: "日期", right: "\(HealthDate.short(date)) \(HealthDate.weekdayName(date))" + (date == model.today ? "（今天）" : ""))
            // mock v7 §5: 用保存的训练 — one tap adds it to this day (the day's trainings stay), then its edit page
            let cards = model.templatesPage?.sessionCards ?? []
            if !cards.isEmpty {
                SubText("用保存的训练", size: 11)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(cards) { c in TemplateCardView(card: c) { model.applySessionTemplate(c.id, date: date) } }
                    }
                }
                HStack(spacing: 8) { Rectangle().fill(t.line).frame(height: 1); SubText("或者从空的开始", size: 11).fixedSize(); Rectangle().fill(t.line).frame(height: 1) }
            }
            SubText("类型（放进来的动作都要是这一类）", size: 11)
            Segmented(theme: t, options: typeNames, selection: $type).accessibilityIdentifier("newSession.type")
            FieldBox(label: "标题", text: $title, placeholder: "例如 Arms", id: "newSession.title")
            HStack(spacing: 8) {
                FieldBox(label: "开始时间（可选）", text: $start, keyboard: .numbersAndPunctuation, placeholder: "19:00", id: "newSession.start")
                if type != .yoga {
                    FieldBox(label: "计划时长 min（可选）", text: $minutes, keyboard: .numberPad, placeholder: "40", id: "newSession.minutes")
                }
            }
            SubText(type == .yoga ? "排在当天最后：SESSION \(n + 1)。下一步选用过的视频或填新的，也可以不放视频。"
                    : "排在当天最后：SESSION \(n + 1)。创建后进入编辑页添加动作" + (type == .run ? "（跑步放一个跑步计划）。" : "。"), size: 11)
            Button(type == .yoga ? "下一步：选视频 →" : "创建并添加动作 →") {
                model.createSession(date: date, type: type, title: title, start: start, minutes: type == .yoga ? "" : minutes)
            }.prpButton(t, block: true).accessibilityIdentifier("newSession.create")
        }
    }
}

/// 「编辑训练」 (full page): date, title, time, length; the workouts (drag ≡ to reorder, × remove, 调整); 添加动作; 删除.
struct SessionEditorPage: View {
    @ObservedObject var model: HealthController
    @State private var deleteText = "删除这次训练"
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    var body: some View {
        if let d = model.sessionEditor {
            VStack(spacing: 0) {
                HStack {
                    Button("取消") { model.sessionEditor = nil }.font(.system(size: 14)).accessibilityIdentifier("sessionEditor.cancel")
                    Spacer(); Text(d.id == nil ? "新建训练" : "编辑训练").font(.system(size: 15, weight: .semibold)); Spacer()
                    Button("保存") { model.saveSessionEditor() }.prpButton(t, small: true).accessibilityIdentifier("sessionEditor.save")
                }.padding(.horizontal, 20).padding(.vertical, 12)
                List {
                    Section {
                        HStack {
                            SubText("日期（可改到别的天）", size: 12); Spacer()
                            DatePicker("日期", selection: Binding(get: { HistoryFilterView.date(d.date) },
                                                                  set: { model.sessionEditor?.date = HealthDate.today($0) }),
                                       in: HistoryFilterView.date(min(d.date, model.today))..., displayedComponents: .date).labelsHidden()
                                .accessibilityIdentifier("sessionEditor.date")
                        }
                        if d.items.isEmpty {
                            Segmented(theme: t, options: typeNames, selection: Binding(get: { d.type }, set: { model.sessionEditor?.type = $0 }))
                        } else {
                            HStack { SubText("类型", size: 12); Spacer(); SubText("\(typeNames.first { $0.0 == d.type }!.1) · 有动作时不能改", size: 12) }
                        }
                        field("标题", \.title, "例如 Chest", "sessionEditor.title")
                        HStack(spacing: 8) {
                            field("开始时间", \.plannedStart, "16:30", "sessionEditor.start", .numbersAndPunctuation)
                            // yoga with a video: the video's length (2026-11-29 A)
                            if d.type != .yoga || !d.hasVideo { field("计划时长 min", \.plannedMin, "60", "sessionEditor.minutes", .numberPad) }
                        }
                    }.listRowBackground(t.paper)
                    if d.type == .yoga {
                        // mock v4 §1: one YouTube video instead of exercises (or none); its length is the planned length
                        Section {
                            field("YouTube 链接", \.videoURL, "https://www.youtube.com/watch?v=…", "sessionEditor.videoURL", .URL)
                            field("视频标题（自己填）", \.videoTitle, "例如 40 Min Gentle Yoga", "sessionEditor.videoTitle")
                            field("时长 · 分钟", \.videoMinutes, "40", "sessionEditor.videoMinutes", .numberPad)
                            if d.hasVideo {
                                Button("不放视频") { model.sessionEditor?.clearVideo() }.font(.system(size: 14)).foregroundStyle(HealthColors.warn)
                                    .accessibilityIdentifier("sessionEditor.clearVideo")
                            }
                        } header: { Text("视频（可不放）").font(.system(size: 12)) } footer: {
                            Text("有视频时计划时长 = 视频时长。不放视频就三项都空着，计划时长在上面填。链接要是 YouTube 的（youtube.com / youtu.be）")
                                .font(.system(size: 11))
                        }.listRowBackground(t.paper)
                        // 2026-11-29 B: the videos of earlier yoga sessions, newest first; a tap fills the three fields
                        Remote(model, "v1/health/yoga/videos", d.id.map { [URLQueryItem(name: "exclude", value: $0)] } ?? [],
                               as: [SessionVideo].self) { recent in
                        if !recent.isEmpty {
                            Section {
                                ForEach(Array(recent.enumerated()), id: \.offset) { k, v in
                                    Button { model.sessionEditor?.use(v) } label: {
                                        HStack(spacing: 10) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(v.title).font(.system(size: 14)).foregroundStyle(t.ink).lineLimit(2)
                                                SubText(YogaRules.videoDetail(v), size: 11)
                                            }
                                            Spacer(minLength: 0)
                                            if d.videoURL.trimmingCharacters(in: .whitespaces) == v.url { Text("✓").foregroundStyle(t.accent) }
                                        }
                                    }.accessibilityIdentifier("sessionEditor.recent.\(k)")
                                }
                            } header: { Text("用过的视频 · 点一下填入").font(.system(size: 12)) }.listRowBackground(t.paper)
                        }
                        }
                    } else {
                    Section {
                        ForEach(Array(d.items.enumerated()), id: \.element.id) { i, item in row(i, item) }
                            .onMove { from, to in model.sessionEditor?.items.move(fromOffsets: from, toOffset: to) }
                        Button("＋ 添加动作") { model.pickerOpen = true }.font(.system(size: 14, weight: .medium)).foregroundStyle(t.accent)
                            .accessibilityIdentifier("sessionEditor.addItems")
                    } header: {
                        HStack { Text("动作 · \(d.items.count)"); Spacer(); Text("拖动 ≡ 调整顺序") }.font(.system(size: 12))
                    } footer: {
                        if d.type == .run { Text("跑步只放一个跑步计划（可以有多段）").font(.system(size: 11)) }
                    }.listRowBackground(t.paper)
                    }
                    if let id = d.id {
                        Section {
                            Button(deleteText) {
                                if deleteText == "删除这次训练" { deleteText = "再点一次确认删除" } else { model.deleteSession(id) }
                            }.foregroundStyle(HealthColors.warn).accessibilityIdentifier("sessionEditor.delete")
                        }.listRowBackground(t.paper)
                    }
                }
                .listStyle(.insetGrouped).scrollContentBackground(.hidden)
                .environment(\.editMode, .constant(.active))           // ≡ handles to drag
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(t.background.ignoresSafeArea())
        }
    }

    func field(_ label: String, _ key: WritableKeyPath<SessionDraft, String>, _ ph: String, _ id: String,
               _ kb: UIKeyboardType = .default) -> some View {
        FieldBox(label: label, text: Binding(get: { model.sessionEditor?[keyPath: key] ?? "" }, set: { model.sessionEditor?[keyPath: key] = $0 }),
                 keyboard: kb, placeholder: ph, id: id)
    }

    @ViewBuilder func row(_ i: Int, _ item: SessionDraft.Item) -> some View {
        let s = model.state, f = model.format
        let saved = s.workouts.contains { $0.id == item.id }
        let (name, detail): (String, String) = {
            if let id = item.exerciseId, let x = s.exercise(id) {
                return (s.category(x.categoryId)?.name ?? x.name, "\(x.name) · \(f.setting(x.setting))")
            }
            if let id = item.supersetId, let ss = s.superset(id) {
                return ("超级组 · \(ss.name)", "\(ss.rounds) 轮 · " + ss.exerciseIds.map { s.exercise($0).flatMap { s.category($0.categoryId)?.name } ?? $0 }.joined(separator: " · "))
            }
            return ("未知动作", "")
        }()
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("#\(i + 1) \(name)").font(.system(size: 13, weight: .semibold))
                SubText(detail, size: 10)
            }
            Spacer(minLength: 6)
            if saved {
                Button("调整") { model.adjustTarget = item.exerciseId != nil ? .workout(item.id) : .superset(item.id) }
                    .buttonStyle(.borderless).font(.system(size: 12)).foregroundStyle(t.accent).accessibilityIdentifier("sessionEditor.adjust.\(item.id)")
            } else {
                SubText("保存后可调整", size: 10)
            }
            Button("×") { model.sessionEditor?.items.removeAll { $0.id == item.id } }
                .buttonStyle(.borderless).foregroundStyle(HealthColors.warn).accessibilityLabel("移除")
                .accessibilityIdentifier("sessionEditor.remove.\(i)")
        }
    }
}

/// 「添加动作」: variants and supersets of the session's type (several at once).
struct ExercisePickerDialog: View {
    @ObservedObject var model: HealthController
    @State private var query = ""
    @State private var picked: [SessionDraft.Item] = []
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        if let d = model.sessionEditor {
            Remote(model, "v1/health/plan-picker", [URLQueryItem(name: "type", value: d.type.rawValue), URLQueryItem(name: "q", value: query)],
                   as: PlanPicker.self) { p in
            DimDialog(theme: t, alwaysScroll: true) {
                HStack { Text("添加动作").font(.system(size: 20, weight: .semibold)); Spacer()
                    Button("取消") { model.pickerOpen = false }.font(.system(size: 13)) }
                TextField("搜索动作或部位", text: $query).font(.system(size: 14)).padding(.horizontal, 10).frame(minHeight: 38)
                    .background(t.paper, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(t.line))
                    .accessibilityIdentifier("picker.search")
                SubText("只列\(typeNames.first { $0.0 == d.type }!.1)类（这次训练的类型）", size: 11)
                ForEach(p.categories) { c in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(c.name).font(.system(size: 13, weight: .semibold))
                        WrapLayout(spacing: 6, lineSpacing: 6) {
                            ForEach(c.variants) { v in
                                let on = picked.contains { $0.exerciseId == v.id }
                                ChipButton(label: "\(v.name)\(on ? " ✓" : "")", selected: on, small: true) { toggle(.init(id: "new." + UUID().uuidString, exerciseId: v.id, supersetId: nil)) }
                                    .accessibilityIdentifier("picker.variant.\(v.id)")
                            }
                        }
                    }.padding(.vertical, 4)
                }
                if !p.supersets.isEmpty {
                    Text("超级组").font(.system(size: 13, weight: .semibold))
                    WrapLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(p.supersets) { ss in
                            let on = picked.contains { $0.supersetId == ss.id }
                            ChipButton(label: "\(ss.name) · \(ss.detail.components(separatedBy: " · ").first ?? "")\(on ? " ✓" : "")", selected: on, small: true) {
                                toggle(.init(id: "new." + UUID().uuidString, exerciseId: nil, supersetId: ss.id))
                            }.accessibilityIdentifier("picker.superset.\(ss.id)")
                        }
                    }
                }
                if p.categories.isEmpty && p.supersets.isEmpty { SubText("没有符合的动作") }
                HStack {
                    Button("＋ 新建超级组") { model.supersetFormOpen = true }.font(.system(size: 12)).accessibilityIdentifier("picker.newSuperset")
                    Spacer()
                    Button("＋ 新动作") { model.libraryType = d.type; model.mineDialog = .category(nil) }.font(.system(size: 12))
                }
                Button("加入 · \(picked.count)") { model.addPicked(picked) }.prpButton(t, block: true).disabled(picked.isEmpty)
                    .accessibilityIdentifier("picker.add")
            }
            }
        }
    }

    func toggle(_ it: SessionDraft.Item) {
        if let i = picked.firstIndex(where: { ($0.exerciseId != nil && $0.exerciseId == it.exerciseId) || ($0.supersetId != nil && $0.supersetId == it.supersetId) }) {
            picked.remove(at: i)
        } else { picked.append(it) }
    }
}

/// 「调整」: the variant's (or superset's) settings, then 「只改这次」 or 「改动作库里的变体」; in the library only 保存.
struct PlanAdjustDialog: View {
    @ObservedObject var model: HealthController
    let target: AdjustTarget
    @State private var form: AdjustForm?
    @State private var uses = 0
    @State private var text: [String: String] = [:]
    @State private var name = ""
    @State private var rounds = ""
    @State private var rest = ""
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    var variantId: String? {
        switch target {
        case .workout(let w): model.state.workouts.first { $0.id == w }?.exerciseId
        case .variant(let v): v
        case .superset: nil
        }
    }
    var superset: SupersetExercise? {
        guard case .superset(let w) = target else { return nil }
        return model.state.workouts.first { $0.id == w }?.supersetExerciseId.flatMap { model.state.superset($0) }
    }

    var body: some View {
        DimDialog(theme: t, alwaysScroll: true) {
            if let ss = superset { supersetBody(ss) }
            else if let vid = variantId, let x = model.state.exercise(vid) { variantBody(x) }
        }.task { await load() }
    }

    func load() async {
        if let ss = superset {
            rounds = String(ss.rounds)
            rest = ss.restBetweenRoundsSecMin.map { "\(NumberText.plain($0))–\(NumberText.plain(ss.restBetweenRoundsSec ?? $0))" }
                ?? NumberText.plain(ss.restBetweenRoundsSec ?? 0)
            return
        }
        guard let vid = variantId, let v: VariantFormAnswer = await model.read("v1/health/variants/\(vid)/form") else { return }
        name = v.name
        if let u: VariantUse = await model.read("v1/health/variants/\(vid)/history") { uses = u.plannedUses }
        let f = v.form
        form = f
        if case .setsReps(let s) = f {
            let w = model.weightUnit == .lb ? (s.weightKg ?? 0) * TrainFormat.poundsPerKg : (s.weightKg ?? 0)
            text = ["sets": s.sets.map(String.init) ?? "", "reps": s.reps.map(String.init) ?? "", "repsMax": s.repsMax.map(String.init) ?? "",
                    "w": numText(w), "rir": s.rir.map(String.init) ?? "", "rest": s.restSec.map { NumberText.plain($0) } ?? ""]
        } else if case let .timed(d, r) = f {
            text = ["durs": d, "rest": r.map { NumberText.plain($0) } ?? ""]
        }
    }

    func box(_ key: String, _ label: String, _ kb: UIKeyboardType = .decimalPad) -> some View {
        FieldBox(label: label, text: Binding(get: { text[key] ?? "" }, set: { text[key] = $0 }), keyboard: kb, id: "adjust.\(key)")
    }

    /// The typed fields as a form (keeps 每侧 / 自重 / PR 测试 / RIR 下限 from the variant).
    var typed: AdjustForm? {
        guard let f = form else { return nil }
        switch f {
        case .setsReps(var s):
            let v = { (k: String) in num(text[k] ?? "") }
            s.sets = v("sets").map { Int($0) }; s.reps = v("reps").map { Int($0) }; s.repsMax = v("repsMax").map { Int($0) }
            s.rir = v("rir").map { Int($0) }; s.restSec = v("rest")
            s.weightKg = v("w").map { model.weightUnit == .lb ? $0 / TrainFormat.poundsPerKg : $0 } ?? 0
            return .setsReps(s)
        case .timed: return .timed(durations: text["durs"] ?? "", restSec: num(text["rest"] ?? ""))
        case .run: return f
        }
    }

    @ViewBuilder func variantBody(_ x: Exercise) -> some View {
        let n = uses
        let library: Bool = { if case .variant = target { true } else { false } }()
        HStack { Text(model.state.category(x.categoryId)?.name ?? x.name).font(.system(size: 20, weight: .semibold)); Spacer()
            Button("取消") { model.adjustTarget = nil }.font(.system(size: 13)) }
        if library { FieldBox(label: "变体名称", text: $name, id: "adjust.name") }
        else { SubText("变体「\(x.name)」· \(n > 0 ? "还有 \(n) 次安排在用" : "没有其他安排在用")", size: 12) }
        switch form {
        case .setsReps?:
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                box("sets", "组数", .numberPad); box("reps", "次数", .numberPad); box("repsMax", "次数上限（可选）", .numberPad)
                box("w", "重量 · \(model.weightUnit.rawValue)（0 = 待定）"); box("rir", "RIR", .numberPad); box("rest", "建议休息 s", .numberPad)
            }
        case .timed?:
            box("durs", "每组时长 s（逗号分隔）", .numbersAndPunctuation); box("rest", "组间休息 s", .numberPad)
        case .run(let rows)?:
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.name).font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 6) {
                        runBox(i, \.minutes, "分钟", .decimalPad); runBox(i, \.speed, "速度 · \(model.format.speedLabel)", .decimalPad)
                        runBox(i, \.incline, "坡度 %", .decimalPad)
                    }
                }
            }
            SubText("速度 1–25 km/h，空着 = 速度待定；坡度 0–15%；备注保持不变", size: 10)
        case nil: EmptyView()
        }
        if library {
            HStack { Spacer()
                Button("保存") { if let f = typed { model.adjust(onlyThis: false, form: f, name: name) } }.prpButton(t).accessibilityIdentifier("adjust.save")
            }
        } else {
            choice("只改这次", "复制成新变体「\(x.name) · \(sessionDate())」，只给这次训练用；其他安排不变", primary: true, id: "adjust.onlyThis") {
                if let f = typed { model.adjust(onlyThis: true, form: f) }
            }
            choice("改动作库里的变体", "\(n > 0 ? "这 \(n) 次安排都跟着变" : "动作库里的变体跟着变")；已完成的记录不变", primary: false, id: "adjust.library") {
                if let f = typed { model.adjust(onlyThis: false, form: f) }
            }
        }
    }

    func runBox(_ i: Int, _ key: WritableKeyPath<AdjustForm.RunRow, String>, _ label: String, _ kb: UIKeyboardType) -> some View {
        FieldBox(label: label, text: Binding(get: {
            if case .run(let rows)? = form, i < rows.count { return rows[i][keyPath: key] } else { return "" }
        }, set: { v in
            if case .run(var rows)? = form, i < rows.count { rows[i][keyPath: key] = v; form = .run(rows) }
        }), keyboard: kb, id: "adjust.run.\(i).\(label)")
    }

    func sessionDate() -> String {
        guard case .workout(let w) = target, let s = model.state.workouts.first(where: { $0.id == w }).flatMap({ model.state.session($0.sessionId) }) else { return "" }
        return HealthDate.short(s.date)
    }

    @ViewBuilder func supersetBody(_ ss: SupersetExercise) -> some View {
        HStack { Text(ss.name).font(.system(size: 20, weight: .semibold)); Spacer()
            Button("取消") { model.adjustTarget = nil }.font(.system(size: 13)) }
        HStack(spacing: 8) {
            FieldBox(label: "轮数", text: $rounds, keyboard: .numberPad, id: "adjust.rounds")
            FieldBox(label: "每轮休息 s（可写区间）", text: $rest, keyboard: .numbersAndPunctuation, id: "adjust.rest")
        }
        choice("只改这次", "复制成新超级组「\(ss.name) · \(sessionDate())」，只给这次训练用", primary: true, id: "adjust.onlyThis") {
            model.adjustSuperset(onlyThis: true, rounds: rounds, rest: rest)
        }
        choice("改动作库里的超级组", "所有用到它的安排都跟着变；已完成的记录不变", primary: false, id: "adjust.library") {
            model.adjustSuperset(onlyThis: false, rounds: rounds, rest: rest)
        }
    }

    func choice(_ title: String, _ sub: String, primary: Bool, id: String, _ action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 14, weight: .semibold))
            SubText(sub, size: 11)
            Button(title, action: action).prpButton(t, primary ? .primary : .ghost, small: true).accessibilityIdentifier(id)
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(primary ? t.accent : t.line))
    }
}

/// 「新建超级组」: name, 2–6 variants of one type (A1, A2 …), rounds, rest between rounds.
struct SupersetDialog: View {
    @ObservedObject var model: HealthController
    @State private var name = ""
    @State private var type = CategoryType.weight
    @State private var ids: [String] = []
    @State private var rounds = "3"
    @State private var rest = "75–90"
    @State private var loaded = false
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, s = model.state
        DimDialog(theme: t, alwaysScroll: true) {
            HStack { Text("新建超级组").font(.system(size: 20, weight: .semibold)); Spacer()
                Button("取消") { model.supersetFormOpen = false }.font(.system(size: 13)) }
            FieldBox(label: "名称", text: $name, placeholder: "例如 Fly + Scap", id: "superset.name")
            if model.sessionEditor == nil {
                Segmented(theme: t, options: typeNames, selection: Binding(get: { type }, set: { type = $0; ids = [] }))
            }
            SubText("变体（2–6 个，同一类型）", size: 11)
            ForEach(Array(ids.enumerated()), id: \.offset) { i, id in
                HStack {
                    Text("A\(i + 1)").font(.system(size: 10, weight: .semibold)).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(t.lime, in: RoundedRectangle(cornerRadius: 7)).foregroundStyle(t.accent)
                    Text(s.exercise(id).map { "\(s.category($0.categoryId)?.name ?? "") · \($0.name)" } ?? id).font(.system(size: 13))
                    Spacer()
                    Button("×") { ids.remove(at: i) }.foregroundStyle(HealthColors.warn)
                }
            }
            Remote(model, "v1/health/plan-picker", [URLQueryItem(name: "type", value: type.rawValue)], as: PlanPicker.self) { p in
            Menu {
                ForEach(p.categories) { c in
                    Section(c.name) { ForEach(c.variants) { v in Button("\(v.name) · \(v.detail)") { if !ids.contains(v.id) { ids.append(v.id) } } } }
                }
            } label: { Text("＋ 选变体").font(.system(size: 13)).foregroundStyle(t.accent) }.accessibilityIdentifier("superset.addVariant")
            }
            HStack(spacing: 8) {
                FieldBox(label: "轮数", text: $rounds, keyboard: .numberPad, id: "superset.rounds")
                FieldBox(label: "每轮休息 s（可写区间）", text: $rest, keyboard: .numbersAndPunctuation, id: "superset.rest")
            }
            Button("保存") { model.addSuperset(name: name, exerciseIds: ids, rounds: rounds, rest: rest) { model.supersetFormOpen = false } }
                .prpButton(t, block: true).accessibilityIdentifier("superset.save")
        }.onAppear {
            guard !loaded else { return }
            loaded = true
            if let d = model.sessionEditor { type = d.type } else if let lt = model.libraryType { type = lt }
        }
    }
}

/// A saved training on 新建训练 (mock v7 §5): type colour on top, length, the first items, when saved and used.
struct TemplateCardView: View {
    let card: TemplateCard
    let add: () -> Void
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        let top = card.type == .run ? Theme(palette: "low").accent : card.type == .yoga ? Theme(palette: "quiet").accent : t.accent
        Button(action: add) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(card.tag).font(.system(size: 10, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 2)
                        .background(top.opacity(0.18), in: Capsule()).foregroundStyle(top)
                    Spacer()
                    SubText(card.minutes, size: 10)
                }
                Text(card.name).font(.system(size: 15, weight: .bold)).foregroundStyle(t.ink).lineLimit(1)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(card.lines, id: \.self) { Text("• " + $0).font(.system(size: 11)).foregroundStyle(t.muted).lineLimit(1) }
                    if card.more > 0 { Text("+\(card.more) 项").font(.system(size: 11)).foregroundStyle(t.muted) }
                }
                Spacer(minLength: 0)
                HStack {
                    SubText(card.saved + (card.uses.isEmpty ? "" : " · " + card.uses), size: 9)
                    Spacer()
                    Text("＋").font(.system(size: 15, weight: .medium)).frame(width: 26, height: 26).background(t.accent, in: Circle()).foregroundStyle(t.paper)
                }
            }
            .padding(12).frame(width: 186, height: 160, alignment: .topLeading)
            .background(t.paper)
            .overlay(alignment: .top) { Rectangle().fill(top).frame(height: 4) }
            .clipShape(RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).stroke(t.line))
        }.buttonStyle(.plain).accessibilityIdentifier("tpl.card.\(card.id)")
    }
}
