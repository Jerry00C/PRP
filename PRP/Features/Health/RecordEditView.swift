import SwiftUI
import HealthModel
import HealthDomain

/// 「编辑记录」 (docs/mocks/PRP_UI_Mock_v4_YogaRun.html §4): a done session's length and feel; strength sets (kg / reps / RIR,
/// ✕ delete, ＋ 加一组); a run's time, distance and both logs (time included, ＋ 加一条). Rules: RecordEditRules.
struct RecordEditorPage: View {
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    var body: some View {
        if let d = model.recordEditor {
            VStack(spacing: 0) {
                HStack {
                    Button("取消") { model.recordEditor = nil }.font(.system(size: 14)).accessibilityIdentifier("rec.cancel")
                    Spacer(); Text("编辑记录").font(.system(size: 15, weight: .semibold)); Spacer()
                    Button("保存") { model.saveRecordEditor() }.prpButton(t, small: true).accessibilityIdentifier("rec.save")
                }.padding(.horizontal, 20).padding(.vertical, 12)
                List {
                    Section {
                        Text(d.title).font(.system(size: 15, weight: .semibold))
                        let isRun = d.items.contains { $0.parts.contains { $0.kind == .run } }
                        if !isRun {
                            box("时长 · 分钟", bind(\.minutes), "50", "rec.minutes", .numberPad)
                        }
                        HStack(spacing: 6) {
                            SubText("感受", size: 12)
                            ForEach([(Feel.easy, "轻松"), (.steady, "适中"), (.hard, "吃力")], id: \.0) { f, name in
                                ChipButton(label: name, selected: d.feel == f, small: true) {
                                    model.recordEditor?.feel = d.feel == f ? nil : f
                                }.accessibilityIdentifier("rec.feel.\(f.rawValue)")
                            }
                        }
                    } footer: { Text("开始 / 结束时间不改；改记录不会改 PR 和计划").font(.system(size: 11)) }
                        .listRowBackground(t.paper)
                    ForEach(Array(d.items.enumerated()), id: \.element.id) { i, item in
                        Section {
                            ForEach(Array(item.parts.enumerated()), id: \.element.id) { p, part in parts(i, p, part, item.isSuperset) }
                            if item.parts.allSatisfy({ $0.rows.isEmpty && ($0.kind != .run || $0.duration.isEmpty) }) {
                                box("原因（可选）", bind(\.items[i].skipReason), "例如 Fatigue", "rec.reason.\(i)")
                            }
                        } header: {
                            let done = item.parts.contains { !$0.rows.isEmpty || ($0.kind == .run && !$0.duration.isEmpty) }
                            HStack { Text("#\(i + 1) \(item.name)"); Spacer(); Text(done ? "Done" : "Skipped") }.font(.system(size: 12))
                        }.listRowBackground(t.paper)
                    }
                }
                .listStyle(.insetGrouped).scrollContentBackground(.hidden)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(t.background.ignoresSafeArea())
        }
    }

    func bind(_ key: WritableKeyPath<RecordDraft, String>) -> Binding<String> {
        Binding(get: { model.recordEditor?[keyPath: key] ?? "" }, set: { model.recordEditor?[keyPath: key] = $0 })
    }

    func box(_ label: String, _ text: Binding<String>, _ ph: String, _ id: String, _ kb: UIKeyboardType = .default) -> some View {
        FieldBox(label: label, text: text, keyboard: kb, placeholder: ph, id: id)
    }

    func cell(_ text: Binding<String>, _ ph: String, _ id: String, _ kb: UIKeyboardType = .decimalPad, width: CGFloat? = nil) -> some View {
        TextField(ph, text: text).keyboardType(kb).font(.system(size: 14, weight: .medium)).monospacedDigit()
            .padding(.horizontal, 8).frame(minHeight: 34).frame(width: width)
            .background(t.background, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(t.line))
            .accessibilityIdentifier(id)
    }

    @ViewBuilder func parts(_ i: Int, _ p: Int, _ part: RecordDraft.Part, _ superset: Bool) -> some View {
        let base = \RecordDraft.items[i].parts[p]
        if superset { Text(part.label).font(.system(size: 13, weight: .semibold)) }
        switch part.kind {
        case .sets:
            HStack { SubText("组", size: 10).frame(width: 24, alignment: .leading); SubText("\(model.weightUnit.rawValue)", size: 10).frame(maxWidth: .infinity, alignment: .leading)
                SubText("reps", size: 10).frame(maxWidth: .infinity, alignment: .leading); SubText("RIR", size: 10).frame(maxWidth: .infinity, alignment: .leading); Spacer().frame(width: 18) }
            ForEach(Array(part.rows.enumerated()), id: \.element.id) { j, _ in
                HStack(spacing: 6) {
                    SubText("\(j + 1)", size: 12).frame(width: 24, alignment: .leading)
                    cell(bind(base.appending(path: \.rows[j].kg)), "kg", "rec.kg.\(i).\(p).\(j)")
                    cell(bind(base.appending(path: \.rows[j].reps)), "reps", "rec.reps.\(i).\(p).\(j)", .numberPad)
                    cell(bind(base.appending(path: \.rows[j].rir)), "—", "rec.rir.\(i).\(p).\(j)", .numberPad)
                    Button("✕") { model.recordEditor?.items[i].parts[p].rows.remove(at: j) }.buttonStyle(.borderless)
                        .foregroundStyle(HealthColors.warn).accessibilityIdentifier("rec.delSet.\(i).\(p).\(j)")
                }
            }
            Button(part.rows.isEmpty ? "＋ 补一组（变成 Done）" : "＋ 加一组") { model.addRecordSet(item: i, part: p) }
                .font(.system(size: 13)).foregroundStyle(t.accent).accessibilityIdentifier("rec.addSet.\(i).\(p)")
        case .timed:
            ForEach(Array(part.rows.enumerated()), id: \.element.id) { j, _ in
                HStack(spacing: 6) {
                    SubText("第 \(j + 1) 组 · 秒", size: 12)
                    cell(bind(base.appending(path: \.rows[j].seconds)), "秒", "rec.sec.\(i).\(p).\(j)", .numberPad)
                    Button("✕") { model.recordEditor?.items[i].parts[p].rows.remove(at: j) }.buttonStyle(.borderless)
                        .foregroundStyle(HealthColors.warn).accessibilityIdentifier("rec.delSet.\(i).\(p).\(j)")
                }
            }
            Button(part.rows.isEmpty ? "＋ 补一组（变成 Done）" : "＋ 加一组") { model.addRecordSet(item: i, part: p) }
                .font(.system(size: 13)).foregroundStyle(t.accent).accessibilityIdentifier("rec.addSet.\(i).\(p)")
        case .run:
            HStack(spacing: 8) {
                box("时长 · mm:ss", bind(base.appending(path: \.duration)), "30:12", "rec.duration", .numbersAndPunctuation)
                box("距离 km（可空）", bind(base.appending(path: \.distance)), "5.2", "rec.distance", .decimalPad)
            }
            SubText("速度 · 坡度（时间 · \(model.format.speedLabel) · %）", size: 11)
            ForEach(Array(part.speedLog.enumerated()), id: \.element.id) { j, _ in
                HStack(spacing: 6) {
                    cell(bind(base.appending(path: \.speedLog[j].time)), "mm:ss", "rec.speedTime.\(j)", .numbersAndPunctuation, width: 70)
                    cell(bind(base.appending(path: \.speedLog[j].speed)), "速度", "rec.speed.\(j)")
                    cell(bind(base.appending(path: \.speedLog[j].incline)), "坡度", "rec.incline.\(j)")
                    Button("✕") { model.recordEditor?.items[i].parts[p].speedLog.remove(at: j) }.buttonStyle(.borderless)
                        .foregroundStyle(HealthColors.warn).accessibilityIdentifier("rec.delSpeed.\(j)")
                }
            }
            Button("＋ 加一条") {
                guard var d = model.recordEditor else { return }
                let last = d.items[i].parts[p].speedLog.last
                d.items[i].parts[p].speedLog.append(.init(id: d.newRowId(), time: "", speed: last?.speed ?? "", incline: last?.incline ?? ""))
                model.recordEditor = d
            }.font(.system(size: 13)).foregroundStyle(t.accent).accessibilityIdentifier("rec.addSpeed")
            SubText("心率（时间 · bpm）", size: 11)
            ForEach(Array(part.heartLog.enumerated()), id: \.element.id) { j, _ in
                HStack(spacing: 6) {
                    cell(bind(base.appending(path: \.heartLog[j].time)), "mm:ss", "rec.heartTime.\(j)", .numbersAndPunctuation, width: 70)
                    cell(bind(base.appending(path: \.heartLog[j].bpm)), "bpm", "rec.bpm.\(j)", .numberPad)
                    Button("✕") { model.recordEditor?.items[i].parts[p].heartLog.remove(at: j) }.buttonStyle(.borderless)
                        .foregroundStyle(HealthColors.warn).accessibilityIdentifier("rec.delHeart.\(j)")
                }
            }
            Button("＋ 加一条") {
                guard var d = model.recordEditor else { return }
                d.items[i].parts[p].heartLog.append(.init(id: d.newRowId(), time: "", bpm: d.items[i].parts[p].heartLog.last?.bpm ?? ""))
                model.recordEditor = d
            }.font(.system(size: 13)).foregroundStyle(t.accent).accessibilityIdentifier("rec.addHeart")
            SubText("这里时间也能改（训练中不能）；保存时按时间重新排序", size: 10)
        }
    }
}
