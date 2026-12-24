import SwiftUI
import UniformTypeIdentifiers
import HealthModel
import HealthDomain

/// Import page (Spec「导入」, mock importPage): 1 / 2 choose dates → 2 / 2 choose file, preview, confirm.
struct ImportPage: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: HealthController
    @State private var picking = false
    @State private var confirming = false
    var t: Theme { app.theme }

    var body: some View {
        if let flow = model.importFlow {
            HStack {
                Button(flow.step == 1 ? "‹ Home" : "‹ Back") { if flow.step == 1 { app.closeImport() } else { update { $0.step = 1 } } }
                    .font(.system(size: 13)).foregroundStyle(t.accent).accessibilityIdentifier("import.back")
                Spacer(); SubText("Health"); Spacer(); SubText("\(flow.step) / 2")
            }
            PageTitle("Import")
            HStack(spacing: 6) {
                Capsule().fill(t.accent).frame(height: 4)
                Capsule().fill(flow.step > 1 ? t.accent : t.line).frame(height: 4)
            }
            if flow.step == 1 { dates(flow) } else { file(flow) }
        }
    }

    private func update(_ f: (inout ImportFlow) -> Void) {
        guard var flow = model.importFlow else { return }
        f(&flow); model.importFlow = flow
    }

    // MARK: 1 / 2

    @ViewBuilder private func dates(_ flow: ImportFlow) -> some View {
        Card(theme: t) {
            Text("选择日期").font(.system(size: 17, weight: .semibold))
            SubText("计划文件只导入这些日期的内容，同日期的未开始计划会被替换；今天以前的日期不导入。动作库 / 食材库文件不受日期限制。")
            FlowChips(items: ImportRangePreset.allCases.map { ($0.title, flow.preset == $0) } + [("自定义", flow.preset == nil)]) { i in
                if i < ImportRangePreset.allCases.count { update { $0.setPreset(ImportRangePreset.allCases[i], today: model.today) } }
                else { update { $0.preset = nil; if $0.from == nil { $0.from = model.today }; if $0.to == nil { $0.to = $0.from } } }
            }
            if flow.preset == nil {
                HStack(spacing: 12) {
                    dateField("From", flow.from) { d in update { $0.from = d; if let to = $0.to, to < d { $0.to = d } } }
                    dateField("To", flow.to) { d in update { $0.to = d; if let f = $0.from, f > d { $0.from = d } } }
                }
            }
        }
        let st = model.state, r = flow.range
        let days = Set(st.sessions.filter { r.contains($0.date) }.map(\.date)).count
        let weights = st.weights.filter { r.contains($0.date) }.count
        SubText("App 内这段日期已有：训练 \(days) 天 · 体重 \(weights) 条").padding(.horizontal, 4)
        Button("Next · 选择文件 →") { update { $0.step = 2 } }.prpButton(t, block: true).accessibilityIdentifier("import.next")
    }

    private func dateField(_ label: String, _ value: String?, _ set: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SubText(label, size: 11)
            DatePicker(label, selection: Binding(get: { Self.date(value ?? model.today) }, set: { set(Self.string($0)) }),
                       displayedComponents: .date).labelsHidden()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private static var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }
    private static func date(_ s: String) -> Date {
        let p = s.split(separator: "-").compactMap { Int($0) }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? Date()
    }
    private static func string(_ d: Date) -> String { HealthDate.today(d, timeZone: .current) }

    // MARK: 2 / 2

    @ViewBuilder private func file(_ flow: ImportFlow) -> some View {
        Card(theme: t) {
            HStack {
                VStack(alignment: .leading, spacing: 5) { SubText("日期"); Text(flow.rangeText).font(.system(size: 17, weight: .semibold)) }
                Spacer()
                Button("修改") { update { $0.step = 1 } }.font(.system(size: 13)).foregroundStyle(t.accent)
            }
        }
        Card(theme: t) {
            Text("选择文件").font(.system(size: 17, weight: .semibold))
            SubText("两种文件：prp_library（动作库 + 食材库，可提前导入）和 prp_plan（每周计划，可附带新的动作 / 食材）。", size: 11)
            HStack(spacing: 8) {
                Button("示例 · 库") { sample("PRP_library", name: "示例 · 动作库 + 食材库") }
                    .prpButton(t, .ghost, small: true, block: true).accessibilityIdentifier("import.sample.lib")
                Button("示例 · Week 1 计划") { samplePlan(flow) }
                    .prpButton(t, .ghost, small: true, block: true).accessibilityIdentifier("import.sample.plan")
            }
            HStack {
                if let u = Bundle.main.url(forResource: "PRP_library", withExtension: "json") { ShareLink("下载库示例 ↓", item: u) }
                Spacer()
                if let u = Bundle.main.url(forResource: "PRP_plan_week1", withExtension: "json") { ShareLink("下载计划示例 ↓", item: u) }
            }.font(.system(size: 12)).foregroundStyle(t.accent)
            Button { picking = true } label: {
                VStack(spacing: 4) {
                    Text(flow.fileName.isEmpty ? "点击选择 JSON 文件" : "已选择 · \(flow.fileName)").font(.system(size: 13, weight: .medium))
                    SubText(flow.fileName.isEmpty ? "type: prp_library / prp_plan · schemaVersion 4 · 小于 2 MB" : "点击更换文件", size: 11)
                }.frame(maxWidth: .infinity, minHeight: 72)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(t.line, style: StrokeStyle(lineWidth: 1, dash: [5])))
            }.buttonStyle(.plain).accessibilityIdentifier("import.pick")
            if let e = flow.error {
                Text("未导入：\(e)").font(.system(size: 12)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("import.error")
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { model.read(try Data(contentsOf: url), name: url.lastPathComponent) }
            catch { update { $0.file = nil; $0.preview = nil; $0.fileName = url.lastPathComponent; $0.error = "无法读取文件" } }
        }
        .task(id: Self.previewKey(flow)) { await model.previewImport() }
        let preview = flow.preview
        if let p = preview { PreviewCard(preview: p, model: model) }
        Button("Import") {
            guard let p = preview else { return }
            if !p.replacedDays.isEmpty || p.manualEdits != nil || (flow.options.overwriteLibrary && p.diff.conflictCount > 0) { confirming = true }
            else { Task { if await model.commit(p) { app.closeImport() } } }
        }.prpButton(t, block: true).disabled(preview.map { $0.isEmpty } ?? true).accessibilityIdentifier("import.go")
        .alert("确认导入？", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("确认导入") { if let p = preview { Task { if await model.commit(p) { app.closeImport() } } } }
        } message: {
            if let p = preview { Text(Self.confirmText(p, overwrite: flow.options.overwriteLibrary)) }
        }
    }

    /// Mock importClick copy.
    /// Asks for a new preview when the file, the dates or a choice changes.
    static func previewKey(_ f: ImportFlow) -> String {
        "\(f.file?.hashValue ?? 0)|\(f.from ?? "")|\(f.to ?? "")|\(f.options.overwriteLibrary)|\(f.options.replaceMacroTarget)"
    }

    static func confirmText(_ p: ImportReview, overwrite: Bool) -> String {
        var lines: [String] = []
        if !p.replacedDays.isEmpty {
            lines.append("\(p.replacedDays.count) 个日期的计划将被替换（训练、未 Log 的餐、每日 macro 设定）：" + p.replacedDays.map(HealthDate.short).joined(separator: "、"))
        }
        if let w = p.manualEdits { lines.append(w.text) }
        if overwrite && p.diff.conflictCount > 0 { lines.append("\(p.diff.conflictCount) 个动作 / 食材将被文件内容覆盖。") }
        lines.append("进行中 / 已完成的训练和已 Log 的餐不受影响。此操作不可撤销。")
        return lines.joined(separator: "\n")
    }

    private func sample(_ resource: String, name: String) {
        guard let u = Bundle.main.url(forResource: resource, withExtension: "json"), let d = try? Data(contentsOf: u) else { return }
        model.read(d, name: name)
    }

    private func samplePlan(_ flow: ImportFlow) {
        sample("PRP_plan_week1", name: "示例 · Week 1 计划（11/23–11/29）")
        if flow.preset != .all {
            update { $0.setPreset(.all, today: model.today) }
            model.show("日期已切换为全部日期")
        }
    }
}

/// Spec 导入 #6: added entries, conflicts, counts, replaced dates, total macro target.
struct PreviewCard: View {
    let preview: ImportReview
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    func names(_ list: [String]) -> String {
        list.prefix(6).joined(separator: "、") + (list.count > 6 ? " 等 \(list.count) 个" : "")
    }

    var body: some View {
        let p = preview, d = p.diff, options = model.importFlow?.options ?? ImportOptions()
        Card(theme: t) {
            Text("预览 · \(p.isPlan ? "计划文件" : "动作库 / 食材库")").font(.system(size: 17, weight: .semibold))
            VStack(spacing: 0) {
                libRow("动作", d.categories.addedNames, d.categories.conflicts.count)
                libRow("变体", d.exercises.addedNames, d.exercises.conflicts.count)
                libRow("超级组", d.supersets.addedNames, d.supersets.conflicts.count)
                libRow("食材", d.ingredients.addedNames, d.ingredients.conflicts.count)
                if d.addedCount == 0 { DetailRow(left: "新增动作 / 食材", right: "无 · 全部已在 App 中") }
                if p.isPlan {
                    DetailRow(left: "训练", right: "\(p.sessions.count) 次 · \(p.workouts.count) 项")
                    DetailRow(left: "餐食", right: "\(p.meals.count) 餐")
                    DetailRow(left: "每日 macro 设定", right: "\(p.dailyTargets.count) 天")
                    DetailRow(left: "日期", right: p.days.isEmpty ? "—"
                              : "\(HealthDate.short(p.days.first!)) — \(HealthDate.short(p.days.last!)) · \(p.days.count) 天")
                }
            }.accessibilityIdentifier("import.preview")
            if d.conflictCount > 0 {
                note {
                    Text("\(d.conflictCount) 个条目与 App 内同 id 但内容不同").font(.system(size: 12)).foregroundStyle(HealthColors.warn)
                    SubText(names(d.conflictNames), size: 11)
                    check("用文件内容覆盖（默认保留 App 的）", options.overwriteLibrary, id: "import.overwrite") { v in
                        model.importFlow?.options.overwriteLibrary = v
                    }
                }
            }
            if let m = p.macroTarget {
                note {
                    let file = "文件 \(NumberText.plain(m.file.kcal.rounded())) kcal（P \(NumberText.plain(m.file.protein)) · C \(NumberText.plain(m.file.carb)) · F \(NumberText.plain(m.file.fat))）"
                    if let a = m.app {
                        Text("总设定：App \(NumberText.plain(a.kcal.rounded())) kcal → \(file)").font(.system(size: 12))
                        check("替换 App 的总设定（默认不替换）", options.replaceMacroTarget, id: "import.replaceTarget") { v in
                            model.importFlow?.options.replaceMacroTarget = v
                        }
                    } else {
                        Text("总设定：App 未设定 → \(file)，将直接采用").font(.system(size: 12))
                    }
                }
            }
            if p.ignoredCount > 0 { SubText("今天以前或所选日期外的 \(p.ignoredCount) 条将被忽略", size: 11) }
            if !p.replacedDays.isEmpty {
                note {
                    Text("这些日期的计划将被替换").font(.system(size: 12)).foregroundStyle(HealthColors.warn)
                    DateChips(days: p.replacedDays)
                    SubText("进行中 / 已完成的训练和已 Log 的餐保留", size: 10)
                }
            }
            // 手动修改 (mock v3 §5): still overwritten by default; the marker is cleared by the import.
            if let w = p.manualEdits {
                Text(w.text).font(.system(size: 12)).foregroundStyle(HealthColors.warn)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("import.manual")
            }
            if !p.newMealTypes.isEmpty {
                SubText("新餐次：" + p.newMealTypes.map(\.name).joined(separator: "、"), size: 11).accessibilityIdentifier("import.newMealTypes")
            }
            if p.isEmpty {
                Text("没有需要导入的内容").font(.system(size: 12)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("import.nothing")
            }
        }
    }

    @ViewBuilder func libRow(_ kind: String, _ added: [String], _ conflicts: Int) -> some View {
        if !added.isEmpty || conflicts > 0 {
            HStack(alignment: .firstTextBaseline) {
                Text("新增\(kind)").font(.system(size: 12)).foregroundStyle(t.muted)
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(added.count)").font(.system(size: 13, weight: .semibold))
                    if !added.isEmpty { SubText(names(added), size: 11).multilineTextAlignment(.trailing) }
                }
            }.padding(.vertical, 7).overlay(alignment: .bottom) { t.line.frame(height: 1) }
        }
    }

    func note<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) { c() }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(t.soft, in: RoundedRectangle(cornerRadius: 12))
    }

    func check(_ label: String, _ on: Bool, id: String, _ set: @escaping (Bool) -> Void) -> some View {
        Button { set(!on) } label: {
            HStack(spacing: 8) {
                Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(t.accent)
                Text(label).font(.system(size: 12)).foregroundStyle(t.ink)
            }
        }.buttonStyle(.plain).accessibilityIdentifier(id).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct DateChips: View {
    let days: [String]
    @EnvironmentObject var app: AppModel
    var body: some View {
        WrapLayout(spacing: 6, lineSpacing: 6) {
            ForEach(days, id: \.self) { d in
                Text(HealthDate.short(d)).font(.system(size: 11)).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(app.theme.paper, in: Capsule())
            }
        }
    }
}

/// Wrapping chips; tap returns the index.
struct FlowChips: View {
    let items: [(String, Bool)]
    let tap: (Int) -> Void
    var body: some View {
        WrapLayout {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                ChipButton(label: item.0, selected: item.1, small: true) { tap(i) }.accessibilityIdentifier("import.range.\(i)")
            }
        }
    }
}

/// Export page (Spec 导出, mock exportPage): dates → preview → 「↓ Export JSON」 (prp_records v5) via the share sheet.
struct ExportPage: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: HealthController
    @State private var file: ExportedFile?
    var t: Theme { app.theme }

    var body: some View {
        if let flow = model.exportFlow {
            HStack {
                Button("‹ Home") { app.closeExport() }.font(.system(size: 13)).foregroundStyle(t.accent)
                Spacer(); SubText("Health"); Spacer()
            }
            PageTitle("Export")
            Card(theme: t) {
                Text("选择日期").font(.system(size: 17, weight: .semibold))
                SubText("导出这些日期内的训练、餐食和体重：计划和实际记录都包含。")
                FlowChips(items: ExportRangePreset.allCases.map { ($0.title, flow.preset == $0) } + [("自定义", flow.preset == nil)]) { i in
                    if i < ExportRangePreset.allCases.count { model.exportFlow?.setPreset(ExportRangePreset.allCases[i], today: model.today) }
                    else { model.exportFlow?.preset = nil; if model.exportFlow?.from == nil { model.exportFlow?.from = model.today; model.exportFlow?.to = model.today } }
                }
                if flow.preset == nil {
                    HStack {
                        DatePicker("From", selection: Binding(get: { HistoryFilterView.date(flow.from ?? model.today) },
                                                               set: { d in let v = HealthDate.today(d); model.exportFlow?.from = v; if let to = model.exportFlow?.to, to < v { model.exportFlow?.to = v } }),
                                   displayedComponents: .date).labelsHidden()
                        SubText("至")
                        DatePicker("To", selection: Binding(get: { HistoryFilterView.date(flow.to ?? model.today) },
                                                             set: { d in let v = HealthDate.today(d); model.exportFlow?.to = v; if let f = model.exportFlow?.from, f > v { model.exportFlow?.from = v } }),
                                   displayedComponents: .date).labelsHidden()
                    }
                }
            }
            Card(theme: t) {
                Text("预览").font(.system(size: 17, weight: .semibold))
                SubText(flow.rangeText).accessibilityIdentifier("export.range")
                if let file { VStack(spacing: 0) { ForEach(file.summary, id: \.0) { DetailRow(left: $0.0, right: $0.1) } }
                    .accessibilityIdentifier("export.preview") } else { ProgressView().frame(maxWidth: .infinity) }
                SubText("JSON 格式 prp_records v5；refs 里附带用到的动作和食材，方便单独阅读。", size: 10)
            }
            .task(id: "\(flow.from ?? "")|\(flow.to ?? "")#\(model.version)") { file = await model.export(flow) }
            if let url = file?.url {
                ShareLink(item: url) {
                    Text("↓ Export JSON").font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 44)
                        .background(t.accent, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(t.paper)
                }.accessibilityIdentifier("export.go")
            }
        }
    }
}
