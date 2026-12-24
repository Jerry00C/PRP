import SwiftUI
import MindModel

// 一念 (docs/mocks/PRP_UI_Mock_v5_Mind.html, 2026-11-29).

/// 「21:40」 on this phone's clock (display only).
enum MindClock {
    static func string(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"
        return f.string(from: d)
    }
}

/// Home 「今天心情」: the visible moods; a tap records it now and opens the sheet. The highlight is today's latest mood.
struct MoodRow: View {
    @ObservedObject var model: MindController
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, moods = model.visibleMoods, on = model.todayMoodId
        let row = HStack(spacing: 6) {
            ForEach(moods) { m in
                Button { model.quickRecord(m.id) } label: {
                    VStack(spacing: 7) { Text(m.symbol).font(.system(size: 25)); Text(m.name).font(.caption).lineLimit(1) }
                        .frame(minWidth: 52, maxWidth: moods.count > 6 ? 58 : .infinity, minHeight: 68)
                        .background(on == m.id ? t.lime : .clear, in: RoundedRectangle(cornerRadius: 15))
                        .foregroundStyle(on == m.id ? t.ink : t.muted)
                }.accessibilityIdentifier("mood.\(m.id)").accessibilityAddTraits(on == m.id ? .isSelected : [])
            }
        }
        if moods.count > 6 { ScrollView(.horizontal, showsIndicators: false) { row } } else { row }
    }
}

/// Home 一念 card: the name and the newest 3 records (mood, 今 / 昨 / date and time); a tap opens the 一念 page.
struct MindTile: View {
    @ObservedObject var model: MindController
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, rows = model.recent
        Button { app.selectTab("Mind") } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("◌").font(.system(size: 25)).padding(.bottom, 14)
                Text("一念").font(.system(size: 18, weight: .medium)).padding(.bottom, 10)
                if rows.isEmpty {
                    Text("点上面的心情记一条").font(.system(size: 10)).foregroundStyle(t.lime)
                } else {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(rows) { r in
                            HStack(spacing: 7) {
                                Text(r.symbol).font(.system(size: 13)).frame(width: 16)
                                Text(r.name).font(.system(size: 11)).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(r.when).font(.system(size: 10).monospacedDigit()).foregroundStyle(t.lime).lineLimit(1)
                            }.accessibilityElement(children: .combine).accessibilityIdentifier("mind.tile.\(r.id)")
                        }
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 18)
        }
        .background(t.accent, in: RoundedRectangle(cornerRadius: 22)).foregroundStyle(t.paper)
        .accessibilityIdentifier("tile.mind")
    }
}

/// The mood chips of the sheets (6 a row).
struct MoodPicker: View {
    let moods: [MindMood]
    let selected: String?
    let pick: (String) -> Void
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 6), spacing: 6) {
            ForEach(moods) { m in
                Button { pick(m.id) } label: {
                    VStack(spacing: 3) { Text(m.symbol).font(.system(size: 19)); Text(m.name).font(.system(size: 10)).lineLimit(1) }
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(selected == m.id ? t.accent : t.soft, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(selected == m.id ? t.paper : t.muted)
                }.accessibilityIdentifier("pick.\(m.id)").accessibilityAddTraits(selected == m.id ? .isSelected : [])
            }
        }
    }
}

/// 「想说点什么…（可不写）」.
struct LineEditor: View {
    @Binding var text: String
    let id: String
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        VStack(alignment: .trailing, spacing: 4) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text).font(.system(size: 15)).scrollContentBackground(.hidden).padding(6)
                    .frame(minHeight: 130).accessibilityIdentifier(id)
                if text.isEmpty {
                    Text("想说点什么…（可不写）").font(.system(size: 15)).foregroundStyle(t.muted.opacity(0.6)).padding(.horizontal, 11).padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
            }
            .background(t.paper, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(t.line))
            Text("\(text.count) / \(MindLimits().maxText)").font(.system(size: 10)).foregroundStyle(text.count > MindLimits().maxText ? HealthColors.warn : t.muted)
        }
    }
}

/// After a tap on a Home mood: 「✓ 已记下 · 21:40」, the mood (changes this record), a line, 「删掉这条」.
struct QuickMoodSheet: View {
    @ObservedObject var model: MindController
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        if let d = model.quick {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SubText("✓ 已记下 · \(MindClock.string(d.at))", size: 13).accessibilityIdentifier("quick.recorded")
                    Spacer()
                    Button("完成") { model.finishQuick() }.prpButton(t, small: true).accessibilityIdentifier("quick.done")
                }
                MoodPicker(moods: model.visibleMoods, selected: d.moodId) { model.quickMood($0) }
                LineEditor(text: Binding(get: { model.quick?.text ?? "" }, set: { model.quick?.text = $0 }), id: "quick.text")
                Button("删掉这条") { model.deleteQuick() }.font(.system(size: 14)).foregroundStyle(HealthColors.warn)
                    .accessibilityIdentifier("quick.delete")
                Spacer(minLength: 0)
            }
            .padding(20).background(t.background.ignoresSafeArea())
        }
    }
}

/// The 一念 page: 「添加心情」, then the records by day, newest first.
struct MindPage: View {
    @ObservedObject var model: MindController
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, days = model.days
        Button { model.openAdd() } label: {
            HStack(spacing: 14) {
                Text("＋").font(.system(size: 28, weight: .light)).frame(width: 50, height: 50)
                    .background(t.accent, in: Circle()).foregroundStyle(t.paper).shadow(color: t.accent.opacity(0.28), radius: 7, y: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text("添加心情").font(.system(size: 17, weight: .semibold)).foregroundStyle(t.ink)
                    SubText("现在 \(MindClock.string(model.now()))", size: 11)
                }
                Spacer(minLength: 6)
                Text(model.visibleMoods.prefix(5).map(\.symbol).joined()).font(.system(size: 15)).tracking(5)
                    .foregroundStyle(t.accent.opacity(0.55)).lineLimit(1)
            }
            .padding(.horizontal, 18).padding(.vertical, 16).frame(maxWidth: .infinity)
            .background(t.lime, in: RoundedRectangle(cornerRadius: 22))
        }.accessibilityIdentifier("mind.add")
        if days.isEmpty {
            HStack { Spacer(); moodsLink }
            VStack(spacing: 10) {
                Text("◌").font(.system(size: 26))
                Text("还没有记录").font(.system(size: 15, weight: .semibold))
                SubText("点上面的按钮，或在首页点一个心情。")
            }.frame(maxWidth: .infinity).padding(.vertical, 28)
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(t.line, style: StrokeStyle(lineWidth: 1, dash: [4])))
        }
        ForEach(Array(days.enumerated()), id: \.element.id) { i, day in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(day.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(t.ink)
                    Spacer()
                    if i == 0 { moodsLink }
                }
                ForEach(day.rows) { r in
                    Button { model.open(r.id) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(r.time).font(.system(size: 11).monospacedDigit()).foregroundStyle(t.muted)
                                Spacer()
                                Text("\(r.symbol) \(r.name)").font(.system(size: 11)).padding(.horizontal, 9).padding(.vertical, 3)
                                    .background(t.lime, in: Capsule()).foregroundStyle(t.ink)
                            }
                            if let x = r.text { Text(x).font(.system(size: 14)).foregroundStyle(t.ink).lineLimit(4).multilineTextAlignment(.leading) }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(t.paper, in: RoundedRectangle(cornerRadius: 18))
                    }.accessibilityIdentifier("mind.entry.\(r.id)")
                }
            }
        }
        if model.hasMoreDays {
            Button("更早的记录") { model.dayLimit += 30 }.prpButton(t, .ghost, block: true).accessibilityIdentifier("mind.more")
        }
    }

    var moodsLink: some View {
        Button("心情 ⚙") { model.moodsOpen = true }.font(.system(size: 12)).foregroundStyle(app.theme.accent).accessibilityIdentifier("mind.moods")
    }
}

/// 「添加心情」 and a record opened on the 一念 page: mood (required), a line, the time (not later than now); delete in two taps.
struct EntryEditorSheet: View {
    @ObservedObject var model: MindController
    @State var draft: EntryDraft
    let original: EntryDraft
    @State private var armed = false
    @State private var askDiscard = false
    @EnvironmentObject var app: AppModel
    init(model: MindController, draft: EntryDraft) { self.model = model; _draft = State(initialValue: draft); original = draft }
    var dirty: Bool { draft != original }
    var body: some View {
        let t = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button("取消") { if dirty { askDiscard = true } else { model.editor = nil } }.font(.system(size: 14)).foregroundStyle(t.accent)
                        .accessibilityIdentifier("editor.cancel")
                    Spacer()
                    Button("保存") { model.saveEditor(draft) }.prpButton(t, small: true).disabled(draft.moodId == nil).opacity(draft.moodId == nil ? 0.45 : 1)
                        .accessibilityIdentifier("editor.save")
                }
                MoodPicker(moods: moodsFor(draft), selected: draft.moodId) { draft.moodId = $0 }
                LineEditor(text: $draft.text, id: "editor.text")
                HStack {
                    SubText("时间", size: 13)
                    Spacer()
                    DatePicker("时间", selection: $draft.at, in: ...model.now(), displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden().accessibilityIdentifier("editor.time")
                }
                if draft.id == nil && draft.moodId == nil { SubText("先选一个心情才能保存", size: 11) }
                if draft.id != nil {
                    HStack(spacing: 10) {
                        if armed {
                            Button("确认删掉？") { model.deleteEditor() }.prpButton(t, .danger, small: true).accessibilityIdentifier("editor.delete")
                            Button("不删") { armed = false }.font(.system(size: 13)).foregroundStyle(t.muted)
                        } else {
                            Button("删掉这条") { armed = true }.font(.system(size: 14)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("editor.delete")
                        }
                    }
                }
            }.padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(t.background.ignoresSafeArea())
        .interactiveDismissDisabled(dirty)
        .confirmationDialog("放弃这条？", isPresented: $askDiscard, titleVisibility: .visible) {
            Button("放弃", role: .destructive) { model.editor = nil }.accessibilityIdentifier("editor.discard")
            Button("继续写", role: .cancel) {}
        }
    }

    /// The visible moods, plus this record's own mood when it is hidden.
    func moodsFor(_ d: EntryDraft) -> [MindMood] {
        var ms = model.visibleMoods
        if let id = d.moodId, !ms.contains(where: { $0.id == id }), let m = model.screen.mood(id) { ms.append(m) }
        return ms
    }
}

/// 「心情 ⚙」: built-in moods can be hidden; own moods edited, hidden or deleted; drag ≡ to reorder.
struct MoodsPage: View {
    @ObservedObject var model: MindController
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        VStack(spacing: 0) {
            HStack {
                Button("‹ 一念") { model.moodsOpen = false }.font(.system(size: 14)).foregroundStyle(t.accent).accessibilityIdentifier("moods.back")
                Spacer(); Text("心情").font(.system(size: 15, weight: .semibold)); Spacer()
                Button("＋ 新心情") { model.moodDialog = MoodDraft(symbol: "", name: "") }.prpButton(t, .light, small: true)
                    .accessibilityIdentifier("moods.new")
            }.padding(.horizontal, 20).padding(.vertical, 12)
            List {
                Section {
                    ForEach(model.screen.moods) { item in
                        let m = item.mood
                        HStack(spacing: 12) {
                            Text(m.symbol).font(.system(size: 18)).frame(width: 26)
                            Text(m.name).font(.system(size: 15))
                            Spacer()
                            if m.builtIn { SubText("自带", size: 11) } else {
                                Circle().fill(Theme(palette: item.themeId).accent).frame(width: 12, height: 12)
                                Button("编辑") { model.moodDialog = MoodDraft(id: m.id, symbol: m.symbol, name: m.name, color: m.color ?? "calm") }.font(.system(size: 13))
                                    .foregroundStyle(t.accent).buttonStyle(.borderless).accessibilityIdentifier("moods.edit.\(m.id)")
                            }
                            Toggle("显示", isOn: Binding(get: { !m.hidden }, set: { model.setHidden(m.id, !$0) })).labelsHidden().tint(t.accent)
                                .accessibilityIdentifier("moods.show.\(m.id)")
                        }
                    }.onMove { model.moveMoods(from: $0, to: $1) }
                } footer: {
                    Text("开关 = 在首页和选择里显示。隐藏的心情，以前的记录照常显示。最多 \(model.screen.limits.maxMoods) 个。").font(.system(size: 11))
                }.listRowBackground(t.paper)
            }
            .listStyle(.insetGrouped).scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
        }
        .background(t.background.ignoresSafeArea())
        .overlay { if let d = model.moodDialog { MoodDialog(model: model, draft: d) } }
        .overlay(alignment: .bottom) { if let toast = model.toast { ToastView(text: toast).padding(.bottom, 40).allowsHitTesting(false) } }
    }
}

/// 「新心情」/ 编辑: one emoji or character and a name of 1–6 characters.
struct MoodDialog: View {
    @ObservedObject var model: MindController
    @State var draft: MoodDraft
    @State private var armed = false
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme
        DimDialog(theme: t, alwaysScroll: true) {
            Text(draft.id == nil ? "新心情" : "编辑心情").font(.system(size: 20, weight: .semibold))
            HStack(alignment: .bottom, spacing: 8) {
                FieldBox(label: "符号", text: $draft.symbol, placeholder: "≋", id: "moodDialog.symbol").frame(width: 90)
                FieldBox(label: "名字", text: $draft.name, placeholder: "焦虑", id: "moodDialog.name")
            }
            SubText("配色 · \(model.screen.palettes.first { $0.id == draft.color }?.name ?? "")", size: 11)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 10), spacing: 8) {
                ForEach(model.screen.palettes) { p in
                    Button { draft.color = p.id } label: {
                        Circle().fill(Theme(palette: p.id).accent).aspectRatio(1, contentMode: .fit)
                            .padding(draft.color == p.id ? 3 : 0)
                            .overlay(Circle().stroke(draft.color == p.id ? t.ink : .clear, lineWidth: 2))
                    }.accessibilityLabel(p.name).accessibilityIdentifier("color.\(p.id)").accessibilityAddTraits(draft.color == p.id ? .isSelected : [])
                }
            }
            SubText("符号：一个 emoji 或字符（例如 😤 ✦ ≋）。名字 1–6 个字，不能和已有的重名。", size: 11)
            HStack {
                if let id = draft.id {
                    Button(armed ? "确认删除？" : "删除") { if armed { model.deleteMood(id) } else { armed = true } }
                        .font(.system(size: 14)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("moodDialog.delete")
                }
                Spacer()
                Button("取消") { model.moodDialog = nil }.prpButton(t, .ghost)
                Button("保存") { model.saveMood(draft) }.prpButton(Theme(palette: draft.color)).accessibilityIdentifier("moodDialog.save")
            }.padding(.top, 6)
        }
    }
}
