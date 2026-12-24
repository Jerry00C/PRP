import SwiftUI
import CloudCore
import Combine
import UIKit
import HealthModel
import HealthDomain
import HealthRuntime

/// Full-screen training (Spec「训练中的画面」「统一的训练流程」). Rules live in `TrainingRuntime`; this view lays out the
/// current page and asks before leaving a running timer.
struct SessionView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: HealthController
    @State private var now = Date()
    @State private var dialog: SessionDialog?
    private let clock = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    var t: Theme { app.theme }

    enum Pending: Equatable { case go(Int), pick(Int), finish }
    enum SessionDialog: Equatable {
        case leave(String, verb: String, then: Pending), exit, finish
        /// Run (mock v4 §2): a new entry at the timer's time when the button was pressed, or an existing one (index).
        case speed(atSec: Double, index: Int?), heart(atSec: Double, index: Int?)
    }

    var body: some View {
        NavigationStack { content.toolbar(.hidden, for: .navigationBar) }
    }

    var content: some View {
        ZStack {
            t.background.ignoresSafeArea()
            if let r = model.runtime {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        top(r)
                        if r.pageKind == .run {
                            // One page, one count-up timer: no session clock, page bars or Back / Next (mock v4 §2).
                            RunPage(model: model, r: r, now: now, open: { dialog = $0 }, end: { dialog = .finish })
                        } else {
                            VideoBox(video: r.category(record: 0)?.video)
                            clockCard(r)
                            bars(r)
                            HStack {
                                SubText("\(r.active.index + 1) / \(r.active.workoutIds.count) · \(cn(r.session.type))\(r.pageKind == .superset ? " · 超级组" : "")")
                                Spacer(); SubText("\(r.completedPages) 项完成")
                            }
                            page(r)
                            nav(r)
                            // mock v7 §3: this exercise's history (a superset: per member)
                            ExerciseHistoryView(model: model, exerciseIds: r.records.map(\.exerciseId), sessionId: r.session.id)
                                .id(r.workoutId)
                        }
                    }.padding(20).frame(maxWidth: 520)
                }.scrollDismissesKeyboard(.interactively)
            }
            if let d = dialog, let r = model.runtime { dialogView(d, r) }
            if let m = model.sessionToast {
                VStack { Spacer(); ToastView(text: m).padding(.bottom, 40) }.allowsHitTesting(false)
            }
        }
        .foregroundStyle(t.ink).tint(t.accent)
        .toolbar {
            // Number pads have no return key: 「完成」 closes the keyboard (values are already saved while typing).
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    .accessibilityIdentifier("keyboard.done")
            }
        }
        .onReceive(clock) { d in now = d; model.tick() }
        .animation(.easeOut(duration: 0.15), value: dialog)
    }

    func cn(_ type: CategoryType) -> String { ["weight": "力量", "yoga": "瑜伽", "run": "跑步"][type.rawValue]! }

    // MARK: leaving

    func guarded(_ verb: String, _ p: Pending, _ r: TrainingRuntime) {
        if let w = r.leaveWarning(verb: verb) { dialog = .leave(w, verb: verb, then: p) } else { perform(p) }
    }

    func perform(_ p: Pending) {
        switch p {
        case .go(let i): model.update { $0.go(to: i, at: Date()) }
        case .pick(let k): model.update { $0.pickSet(k) }
        case .finish: model.update { $0.stopTimer() }; dialog = .finish
        }
    }

    // MARK: chrome

    func top(_ r: TrainingRuntime) -> some View {
        HStack {
            Button("‹ Exit") { dialog = .exit }.font(.system(size: 13)).accessibilityIdentifier("session.exit")
            Spacer()
            SubText(r.pageKind == .run ? "S\(r.session.order + 1) · \(r.session.title ?? "Run")" : r.topTitle)
                .lineLimit(1).accessibilityIdentifier("session.title")
            Spacer()
            switch r.pageKind {
            case .timed:
                Button("Auto \(r.active.auto ? "on" : "off")") {
                    let on = !r.active.auto
                    model.update { $0.setAuto(on) }
                    model.toastInSession(on ? "Auto 开：到目标时间自动完成这一组" : "Auto 关：到时间继续计时，点完成记录实际时长")
                }.prpButton(t, .ghost, small: true).accessibilityIdentifier("session.auto")
            case .run:
                Button("\(model.runUnit.rawValue) ⇄") {
                    let all = RunDisplayUnit.allCases
                    model.setRunUnit(all[(all.firstIndex(of: model.runUnit)! + 1) % all.count])
                }.prpButton(t, .ghost, small: true).accessibilityLabel("切换速度单位")
                    .accessibilityValue(model.runUnit.rawValue).accessibilityIdentifier("session.unit")
            default:
                Button("\(model.weightUnit.rawValue) ⇄") { model.setWeightUnit(model.weightUnit == .kg ? .lb : .kg) }
                    .prpButton(t, .ghost, small: true).accessibilityIdentifier("session.unit")
            }
        }
    }

    func clockCard(_ r: TrainingRuntime) -> some View {
        let s = Int(r.seconds(at: now))
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                SubText("Session")
                Text(String(format: "%02d:%02d", s / 60, s % 60)).font(.system(size: 30, weight: .medium).monospacedDigit())
                    .accessibilityIdentifier("session.clock")
            }
            Spacer()
            Text(r.isPaused ? "Paused" : "● Live").font(.system(size: 11)).foregroundStyle(r.isPaused ? t.muted : t.accent)
            Button { model.update { r.isPaused ? $0.resume(at: Date()) : $0.pause(at: Date()) } } label: {
                Text(r.isPaused ? "▶" : "❚❚").frame(width: 40, height: 40).background(t.soft, in: Circle())
            }.accessibilityLabel(r.isPaused ? "继续" : "暂停").accessibilityIdentifier("session.pause")
        }.padding(16).background(t.paper, in: RoundedRectangle(cornerRadius: 18))
    }

    func bars(_ r: TrainingRuntime) -> some View {
        GeometryReader { g in
            let bars = r.pageBars, total = CGFloat(bars.reduce(0) { $0 + $1.weight }), gap: CGFloat = 4
            HStack(spacing: gap) {
                ForEach(Array(bars.enumerated()), id: \.offset) { n, b in
                    Button { if n != r.active.index { guarded("离开", .go(n), r) } } label: {
                        Capsule().fill(b.current ? t.accent : b.complete ? t.lime : t.line)
                            .frame(width: max(8, (g.size.width - gap * CGFloat(bars.count - 1)) * CGFloat(b.weight) / max(total, 1)), height: 8)
                    }.buttonStyle(.plain).accessibilityLabel(b.name)
                }
            }
        }.frame(height: 10)
    }

    func nav(_ r: TrainingRuntime) -> some View {
        let last = r.active.index == r.active.workoutIds.count - 1
        return HStack(spacing: 10) {
            Button("← Back") { guarded("离开", .go(r.active.index - 1), r) }
                .prpButton(t, .ghost, block: true).disabled(r.active.index == 0).accessibilityIdentifier("session.back")
            if last {
                Button("Finish ✓") { guarded("提交", .finish, r) }.prpButton(t, block: true).accessibilityIdentifier("session.finish")
            } else {
                Button("Next →") { guarded("离开", .go(r.active.index + 1), r) }.prpButton(t, block: true).accessibilityIdentifier("session.next")
            }
        }.padding(.top, 6)
    }

    // MARK: pages

    @ViewBuilder func page(_ r: TrainingRuntime) -> some View {
        switch r.pageKind {
        case .strength: StrengthPage(model: model, r: r, now: now)
        case .superset: SupersetPage(model: model, r: r, now: now)
        case .timed: TimedPage(model: model, r: r, now: now, pick: { k in guarded("切换", .pick(k), r) })
        case .run: EmptyView()
        }
    }

    // MARK: dialogs

    @ViewBuilder func dialogView(_ d: SessionDialog, _ r: TrainingRuntime) -> some View {
        switch d {
        case let .leave(message, verb, then):
            DimDialog(theme: t) {
                Text("还在计时").font(.system(size: 20, weight: .semibold))
                Text(message).font(.system(size: 13))
                HStack {
                    Spacer()
                    Button("留在这里") { dialog = nil }.prpButton(t, .ghost).accessibilityIdentifier("leave.stay")
                    Button("停止并\(verb)") { dialog = nil; model.update { $0.stopTimer() }; perform(then) }
                        .prpButton(t).accessibilityIdentifier("leave.go")
                }.padding(.top, 8)
            }
        case .exit:
            DimDialog(theme: t) {
                Text("退出训练？").font(.system(size: 20, weight: .semibold))
                Text(r.exitMessage).font(.system(size: 13))
                HStack {
                    Spacer()
                    Button("Continue") { dialog = nil }.prpButton(t, .ghost)
                    Button("Save & exit") { dialog = nil; model.exitSession() }.prpButton(t).accessibilityIdentifier("exit.save")
                }.padding(.top, 8)
            }
        case let .speed(atSec, index):
            RunLogDialog(model: model, r: r, kind: .speed, atSec: atSec, index: index) { dialog = nil }
        case let .heart(atSec, index):
            RunLogDialog(model: model, r: r, kind: .heart, atSec: atSec, index: index) { dialog = nil }
        case .finish:
            FinishDialog(model: model, r: r, now: now, back: { dialog = nil })
        }
    }
}

// MARK: - Shared pieces

/// Number box with its own text while typing; commits parsed values (nil = empty).
struct NumberBox: View {
    let label: String
    var range: String? = nil
    let value: Double?
    var placeholder = ""
    var decimals = true
    var id: String
    let commit: (Double?) -> Void
    @State private var text = ""
    @EnvironmentObject var app: AppModel

    static func text(_ v: Double?) -> String { v.map { NumberText.plain(($0 * 100).rounded() / 100) } ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(label).font(.system(size: 10)).foregroundStyle(app.theme.muted)
                if let range { Text(range).font(.system(size: 9)).foregroundStyle(app.theme.accent) }
            }
            TextField(placeholder, text: $text).keyboardType(decimals ? .decimalPad : .numberPad)
                .font(.system(size: 16, weight: .medium)).padding(.horizontal, 8).frame(minHeight: 38)
                .background(app.theme.paper, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(app.theme.line))
                .accessibilityIdentifier(id)
                .onChange(of: text) { s in
                    let trimmed = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
                    if trimmed.isEmpty { if value != nil { commit(nil) }; return }
                    guard let v = Double(trimmed), v >= 0 else { return }
                    if v != value { commit(decimals ? v : v.rounded()) }
                }
        }
        .onAppear { text = Self.text(value) }
        .onChange(of: value) { v in if Double(text.replacingOccurrences(of: ",", with: ".")) != v { text = Self.text(v) } }
    }
}

struct RestBar: View {
    @ObservedObject var model: HealthController
    let r: TrainingRuntime
    let now: Date
    @EnvironmentObject var app: AppModel
    var body: some View {
        let left = max(0, r.active.restUntil.map { $0.timeIntervalSince(now) } ?? 0), s = r.restSuggestion
        HStack(spacing: 10) {
            Text("Rest").font(.system(size: 12)).foregroundStyle(app.theme.muted)
            Text(String(format: "%02d:%02d", Int(left.rounded(.up)) / 60, Int(left.rounded(.up)) % 60))
                .font(.system(size: 15, weight: .semibold).monospacedDigit()).accessibilityIdentifier("rest.left")
            if s.sec > 0 { SubText(s.text, size: 10) }
            Spacer()
            Button("↻ \(TrainFormat.rest(s.sec > 0 ? s.sec : 90))") { model.update { $0.restartRest(at: Date()) } }.font(.system(size: 12))
            Button("Skip") { model.update { $0.skipRest() } }.font(.system(size: 12))
        }.padding(.top, 10).overlay(alignment: .top) { app.theme.line.frame(height: 1) }
    }
}

struct HistoryRow: View {
    let items: [(String, String)]
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack(spacing: 10) {
            ForEach(items, id: \.0) { k, v in
                VStack(alignment: .leading, spacing: 3) { SubText(k, size: 11); Text(v).font(.system(size: 15, weight: .semibold)) }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(app.theme.paper, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

// MARK: - Strength

struct SetRow: View {
    @ObservedObject var model: HealthController
    let r: TrainingRuntime
    let record: Int
    let set: Int
    let label: String
    @EnvironmentObject var app: AppModel

    var body: some View {
        let d = r.strengthSets(workout: r.workoutId, record: record)[set]
        let x: SetsRepsSetting? = { if case .setsReps(let s)? = r.exercise(record: record)?.setting { s } else { nil } }()
        let bw = x?.bodyweight == true, unit = model.weightUnit.rawValue, f = model.format
        HStack(alignment: .bottom, spacing: 8) {
            Text(label).font(.system(size: 12, weight: .semibold)).frame(width: 30, alignment: .leading).padding(.bottom, 10)
            NumberBox(label: bw ? "+\(unit)" : unit, value: d.weightKg.map { f.displayWeight($0) }, placeholder: bw ? "0" : "待定",
                      id: "set.weight.\(record).\(set)") { v in
                let kg = v.map { model.weightUnit == .lb ? $0 / TrainFormat.poundsPerKg : $0 }
                model.update { $0.setWeight(record: record, set: set, kg: kg) }
            }
            NumberBox(label: "reps\(x?.perSide == true ? "/侧" : "")", range: x?.repsMax.map { "\(x!.reps)–\($0)" },
                      value: d.reps.map(Double.init), decimals: false, id: "set.reps.\(record).\(set)") { v in
                model.update { $0.setReps(record: record, set: set, reps: v.map { Int($0) }) }
            }
            NumberBox(label: "RIR", range: x?.rirMin.map { "\($0)–\(x!.rir ?? $0)" }, value: d.rir.map(Double.init), placeholder: "—",
                      decimals: false, id: "set.rir.\(record).\(set)") { v in
                model.update { $0.setRIR(record: record, set: set, rir: v.map { min(10, Int($0)) }) }
            }
            Button {
                if let m = model.update({ $0.toggleSet(record: record, set: set, at: Date()) }) ?? nil { model.toastInSession(m) }
            } label: {
                Text("✓").font(.system(size: 17, weight: .bold)).frame(width: 42, height: 40)
                    .background(d.done ? app.theme.accent : app.theme.soft, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(d.done ? app.theme.paper : app.theme.muted)
            }.buttonStyle(.plain).accessibilityLabel("完成 \(label)").accessibilityIdentifier("set.check.\(record).\(set)")
                .accessibilityAddTraits(d.done ? .isSelected : [])
        }.padding(10).background(d.done ? app.theme.lime.opacity(0.5) : .clear, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct StrengthPage: View {
    @ObservedObject var model: HealthController
    let r: TrainingRuntime
    let now: Date
    @EnvironmentObject var app: AppModel
    var body: some View {
        let x = r.exercise(record: 0), c = r.category(record: 0), f = model.format
        let sets = r.strengthSets(workout: r.workoutId, record: 0)
        Text(c?.name ?? "").font(.system(size: 28, weight: .semibold)).accessibilityIdentifier("session.exercise")
        SubText(x?.name ?? "", size: 13)
        RemoteMaybe(model, "v1/health/exercises/\(x?.id ?? "-")/last-best", as: ActualSet?.self) { best in
            let last = best ?? nil
            HistoryRow(items: [("Last", last.map { "\(f.weight($0.weightKg)) × \($0.reps)" } ?? "—"),
                               ("PR", c?.prKg.map { f.weight($0) } ?? "—")])
        }
        Card(theme: app.theme) {
            HStack {
                Text("Sets").font(.system(size: 17, weight: .semibold)); Spacer()
                if case .setsReps(let s)? = x?.setting {
                    SubText((s.isPrTest == true ? "PR test · " : "") + "\(f.weightText(s)) × \(TrainFormat.range(Double(s.reps), s.repsMax.map(Double.init)))"
                            + (s.perSide == true ? "/侧" : "") + (s.rir.map { " · RIR \(TrainFormat.range(Double(s.rirMin ?? $0), Double($0)))" } ?? ""), size: 11)
                }
            }
            ForEach(sets.indices, id: \.self) { j in SetRow(model: model, r: r, record: 0, set: j, label: "\(j + 1)") }
            RestBar(model: model, r: r, now: now)
        }
        HStack {
            SubText("\(sets.filter(\.done).count) / \(sets.count) sets")
            Spacer()
            if let gap = sets.last(where: { ($0.restSec ?? 0) > 0 })?.restSec { SubText("上组间隔 \(TrainFormat.rest(gap))") }
        }
    }
}

struct SupersetPage: View {
    @ObservedObject var model: HealthController
    let r: TrainingRuntime
    let now: Date
    @EnvironmentObject var app: AppModel
    var body: some View {
        let ss = r.superset!, n = r.records.count
        Text(ss.name).font(.system(size: 28, weight: .semibold)).accessibilityIdentifier("session.exercise")
        SubText("\(ss.rounds) 轮 · 每轮做完 \((0..<n).map { "A\($0 + 1)" }.joined(separator: " → ")) 再休息 \(TrainFormat.rest(ss.restBetweenRoundsSec ?? 0))", size: 13)
        Card(theme: app.theme) {
            ForEach(0..<n, id: \.self) { k in
                HStack(alignment: .top, spacing: 8) {
                    Text("A\(k + 1)").font(.system(size: 10, weight: .semibold)).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(app.theme.lime, in: RoundedRectangle(cornerRadius: 7)).foregroundStyle(app.theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.category(record: k)?.name ?? "").font(.system(size: 13, weight: .semibold))
                        if let e = r.exercise(record: k) { SubText(model.format.setting(e.setting, superset: ss.rounds), size: 11) }
                    }
                }
            }
            ForEach(0..<ss.rounds, id: \.self) { j in
                RoundHeader(text: "第 \(j + 1) 轮")
                ForEach(0..<n, id: \.self) { k in
                    if case .strength? = r.records[safe: k] { SetRow(model: model, r: r, record: k, set: j, label: "A\(k + 1)") }
                }
            }
            RestBar(model: model, r: r, now: now)
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: - Timed

struct TimedPage: View {
    @ObservedObject var model: HealthController
    let r: TrainingRuntime
    let now: Date
    let pick: (Int) -> Void
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let sets = r.timedSets(workout: r.workoutId), j = r.active.cursor, s = sets[j], c = r.category(record: 0)
        let tgt = s.target, on = r.isTiming && !s.done, el = r.timerElapsed(at: now) ?? 0
        let pct = s.done ? 1 : on ? min(1, max(0, el / max(tgt, 1))) : 0
        let disp = r.timerDisplay(at: now), b = r.timedBounds(set: j)
        Text(c?.name ?? "").font(.system(size: 28, weight: .semibold)).accessibilityIdentifier("session.exercise")
        SubText(r.exercise(record: 0)?.name ?? "", size: 13)
        Card(theme: t) {
            WrapLayout(spacing: 6, lineSpacing: 6) {
                ForEach(sets.indices, id: \.self) { k in
                    ChipButton(label: "\(k + 1) · \(TrainFormat.hold(sets[k].target))\(sets[k].done ? " ✓" : "")", selected: k == j, small: true) {
                        if k != j { pick(k) }
                    }.accessibilityIdentifier("timed.set.\(k)")
                }
            }
            ZStack {
                Circle().stroke(t.soft, lineWidth: 14)
                Circle().trim(from: 0, to: pct).stroke(t.accent, style: StrokeStyle(lineWidth: 14, lineCap: .round)).rotationEffect(.degrees(-90))
                VStack(spacing: 4) {
                    SubText(s.done ? "DONE" : on ? "第 \(j + 1) 组" : "第 \(j + 1) 组 · 未开始", size: 11)
                    Text(s.done ? TrainFormat.hold(s.seconds ?? 0) : on ? disp.text : String(format: "%02d:%02d", Int(tgt) / 60, Int(tgt) % 60))
                        .font(.system(size: 36, weight: .semibold).monospacedDigit())
                        .foregroundStyle(on && disp.over ? HealthColors.warn : t.ink).accessibilityIdentifier("timed.left")
                    SubText("目标 \(TrainFormat.hold(tgt))", size: 11)
                }
            }.frame(width: 210, height: 210).frame(maxWidth: .infinity)
            if !s.done {
                if case .timed(let x)? = r.exercise(record: 0)?.setting, x.secondsMin != nil {
                    SubText("计划区间 \(TrainFormat.hold(b.lowerBound)) – \(TrainFormat.hold(b.upperBound))").frame(maxWidth: .infinity)
                }
                HStack(spacing: 10) {
                    Button("−5s") { model.update { $0.adjustTarget(by: -5) } }.prpButton(t, .ghost, small: true).disabled(!r.canAdjust(by: -5))
                        .accessibilityIdentifier("timed.minus")
                    if on { Button("↻ 重新计时") { model.update { $0.restartTimer(at: Date()) }; model.toastInSession("已重新计时") }.prpButton(t, .ghost, small: true) }
                    Button("+5s") { model.update { $0.adjustTarget(by: 5) } }.prpButton(t, .ghost, small: true).disabled(!r.canAdjust(by: 5))
                        .accessibilityIdentifier("timed.plus")
                }.frame(maxWidth: .infinity)
            }
            if let cue = c?.cue, !cue.isEmpty { SubText(cue, size: 12) }
            if s.done {
                Button("✓ 已完成 · 撤销") { model.update { $0.undoSet(j) } }.prpButton(t, .ghost, block: true).accessibilityIdentifier("timed.undo")
            } else if on {
                Button("✓ 完成这一组") { if let m = model.update({ $0.completeSet(at: Date()) }) ?? nil { model.toastInSession(m) } }
                    .prpButton(t, .light, block: true).accessibilityIdentifier("timed.complete")
            } else {
                Button("▶ Start") { model.update { $0.startTimer(at: Date()) } }.prpButton(t, block: true).accessibilityIdentifier("timed.start")
            }
            SubText(r.active.auto ? "Auto 开：到目标时间自动完成这一组" : "Auto 关：到时间后继续计时，点「完成这一组」记录实际时长", size: 10)
                .frame(maxWidth: .infinity)
            if r.session.type != .yoga && r.restSuggestion.sec > 0 { RestBar(model: model, r: r, now: now) }
        }
    }
}

// MARK: - Run (mock v4 §2)

/// Treadmill run: the plan above a count-up timer; 「＋ 速度 / 坡度」 and 「＋ 心率」 stamp the timer's time; two columns below.
struct RunPage: View {
    @ObservedObject var model: HealthController
    let r: TrainingRuntime
    let now: Date
    let open: (SessionView.SessionDialog) -> Void
    let end: () -> Void
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    var body: some View {
        let f = model.format, plan = r.runPlanView(at: now, format: f), log = r.runDraft(workout: r.workoutId)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(plan.title.uppercased()).font(.system(size: 10, weight: .semibold)).kerning(1.2).foregroundStyle(t.muted)
                Spacer()
                if let o = plan.overrun { Text(o).font(.system(size: 11)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("run.overrun") }
            }
            ForEach(Array(plan.rows.enumerated()), id: \.offset) { k, row in
                HStack {
                    Text((row.phase == .current ? "▶ " : "") + "\(row.name) · \(row.range)")
                    Spacer()
                    Text(row.target)
                }
                .font(.system(size: 12, weight: row.phase == .current ? .semibold : .regular))
                .foregroundStyle(row.phase == .current ? t.ink : t.muted)
                .strikethrough(row.phase == .past, color: t.line)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(row.phase == .current ? t.lime : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .combine).accessibilityIdentifier("run.plan.\(k)")
            }
            if let n = plan.rows.first(where: { $0.phase == .current })?.note { SubText("\(n)", size: 11).padding(.leading, 10) }
        }

        CountdownRow(model: model, r: r, now: now)                          // mock v7 §4: above the timer
        VStack(spacing: 8) {
            Text(TrainFormat.timer(r.seconds(at: now))).font(.system(size: 72, weight: .semibold).monospacedDigit())
                .minimumScaleFactor(0.6).lineLimit(1)
                .accessibilityIdentifier("run.timer")
            HStack(spacing: 8) {
                if !r.runStarted {
                    Button("▶ Start") { model.update { $0.resume(at: Date()) } }.prpButton(t).accessibilityIdentifier("run.start")
                } else if r.isPaused {
                    Button("▶ 继续") { model.update { $0.resume(at: Date()) } }.prpButton(t).accessibilityIdentifier("run.start")
                } else {
                    Button("❚❚ 暂停") { model.update { $0.pause(at: Date()) } }.prpButton(t, .ghost, small: true).accessibilityIdentifier("run.pause")
                }
                Button("■ 结束") { end() }.prpButton(t, .ghost, small: true).accessibilityIdentifier("run.end")
            }
        }.frame(maxWidth: .infinity).padding(16).background(t.paper, in: RoundedRectangle(cornerRadius: 18))

        HStack(spacing: 8) {
            Button("＋ 速度 / 坡度") { open(.speed(atSec: r.seconds(at: Date()), index: nil)) }
                .prpButton(t, block: true).accessibilityIdentifier("run.addSpeed")
            Button("＋ 心率") { open(.heart(atSec: r.seconds(at: Date()), index: nil)) }
                .prpButton(t, .light, block: true).accessibilityIdentifier("run.addHeart")
        }.disabled(!r.runStarted).opacity(r.runStarted ? 1 : 0.5)
        if !r.runStarted { SubText("按 ▶ Start 开始计时后才能记录", size: 10) }

        HStack(alignment: .top, spacing: 8) {
            column("速度 · 坡度", f.speedLabel, rows: log.speedLog.enumerated().reversed().map { i, e in
                (i, TrainFormat.timer(e.atSec), f.speedEntry(e))
            }, id: "run.speed") { i in open(.speed(atSec: log.speedLog[i].atSec, index: i)) }
            column("心率", "bpm", rows: log.heartLog.enumerated().reversed().map { i, e in
                (i, TrainFormat.timer(e.atSec), "♥ \(e.bpm)")
            }, id: "run.heart") { i in open(.heart(atSec: log.heartLog[i].atSec, index: i)) }
        }
        if let ex = r.records.first?.exerciseId {
            RemoteMaybe(model, "v1/health/exercises/\(ex)/last-run", [URLQueryItem(name: "exclude", value: r.session.id)],
                        as: LastRunView?.self) { v in
                if let last = v ?? nil { LastRunCard(v: last, nowSec: r.runStarted ? r.seconds(at: now) : nil) }   // mock v7 §4: 上一次
            }
        }
    }

    func column(_ title: String, _ unit: String, rows: [(Int, String, String)], id: String, tap: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(title) · \(unit)".uppercased()).font(.system(size: 10, weight: .semibold)).kerning(1).foregroundStyle(t.muted)
                .padding(.bottom, 4)
            if rows.isEmpty { SubText("还没有记录", size: 11).padding(.vertical, 6) }
            ForEach(Array(rows.enumerated()), id: \.element.0) { n, row in
                Button { tap(row.0) } label: {
                    HStack {
                        Text(row.1).foregroundStyle(t.muted).monospacedDigit()
                        Spacer()
                        Text(row.2).fontWeight(n == 0 ? .semibold : .regular).monospacedDigit()
                    }.font(.system(size: 13)).padding(.vertical, 7).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("\(id).\(row.0)")
                if n < rows.count - 1 { Divider() }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .topLeading).background(t.paper, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// 「＋ 速度 / 坡度」「＋ 心率」 and tapping an entry: the time is fixed (when the button was pressed); values can change;
/// an existing entry can be deleted.
struct RunLogDialog: View {
    enum Kind { case speed, heart }
    @ObservedObject var model: HealthController
    let r: TrainingRuntime
    let kind: Kind
    let atSec: Double
    let index: Int?
    let close: () -> Void
    @State private var speed = ""
    @State private var incline = ""
    @State private var bpm = ""
    @EnvironmentObject var app: AppModel

    var body: some View {
        let f = model.format
        DimDialog(theme: app.theme) {
            HStack {
                Text(index == nil ? (kind == .speed ? "速度 / 坡度" : "心率") : "\(TrainFormat.timer(atSec)) 的记录")
                    .font(.system(size: 20, weight: .semibold))
                Spacer()
                StatusPill(text: index == nil ? "记在 \(TrainFormat.timer(atSec))" : "时间不能改", style: .planned)
            }
            if kind == .speed {
                HStack(spacing: 8) {
                    FieldBox(label: "速度 · \(f.speedLabel)", text: $speed, keyboard: .decimalPad, placeholder: "例如 11.5", id: "log.speed")
                    FieldBox(label: "坡度 · %（可空）", text: $incline, keyboard: .decimalPad, placeholder: "例如 2", id: "log.incline")
                }
                SubText(index == nil ? "预填上一条；还没有记录时预填当前段的目标。速度 1–25 km/h，坡度 0–15。计时器不停。" : "速度 1–25 km/h，坡度 0–15", size: 10)
            } else {
                FieldBox(label: "bpm", text: $bpm, keyboard: .numberPad, placeholder: "例如 150", id: "log.bpm")
                SubText("30–250" + (index == nil ? "。预填上一条。" : ""), size: 10)
            }
            HStack {
                if let i = index {
                    Button("删除这条") { model.update { kind == .speed ? $0.deleteSpeed(i) : $0.deleteHeart(i) }; close() }
                        .font(.system(size: 13)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("log.delete")
                }
                Spacer()
                Button("取消", action: close).prpButton(app.theme, .ghost)
                Button(index == nil ? "记录" : "保存", action: save).prpButton(app.theme).accessibilityIdentifier("log.save")
            }.padding(.top, 8)
        }
        .onAppear {
            let d = r.runDraft(workout: r.workoutId)
            if kind == .speed {
                let e = index.map { d.speedLog[$0] }
                let p = e.map { ($0.speedKmh as Double?, $0.inclinePct) } ?? r.speedPrefill(at: Date())
                speed = p.0.map(f.speed) ?? ""
                incline = p.1.map { NumberText.plain($0) } ?? ""
            } else {
                bpm = (index.map { d.heartLog[$0].bpm } ?? r.heartPrefill).map(String.init) ?? ""
            }
        }
    }

    func save() {
        let message: String?
        if kind == .speed {
            guard let v = RunRules.parseSpeed(speed, unit: model.runUnit).value else { model.toastInSession("速度需为 1–25 km/h"); return }
            let inc = RunRules.parseIncline(incline)
            if inc == .invalid { model.toastInSession("坡度需为 0–15"); return }
            message = model.update { rt in index.map { rt.updateSpeed($0, kmh: v, incline: inc.value) } ?? rt.logSpeed(v, incline: inc.value, atSec: atSec) } ?? nil
        } else {
            guard let v = RunRules.parseBPM(bpm).value else { model.toastInSession("心率需为 30–250 的整数"); return }
            message = model.update { rt in index.map { rt.updateHeart($0, bpm: Int(v)) } ?? rt.logHeart(Int(v), atSec: atSec) } ?? nil
        }
        if let message { model.toastInSession(message); return }
        close()
    }
}

// MARK: - Finish

struct FinishDialog: View {
    @ObservedObject var model: HealthController
    let r: TrainingRuntime
    let now: Date
    let back: () -> Void
    @State private var rangeStep = false
    @State private var speedR: [MinuteRange] = []
    @State private var heartR: [MinuteRange] = []
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }

    func input(_ f: (inout FinishInput) -> Void) { model.update { f(&$0.finishInput) } }

    /// The run with entries (mock v7 §4: their time ranges are typed on a second page).
    var runWithLogs: (id: String, log: RunDraft, sec: Double)? {
        guard let id = r.active.workoutIds.first(where: { w in r.active.drafts[w]?.contains { if case .run = $0 { return true }; return false } == true }) else { return nil }
        let log = r.runDraft(workout: id)
        guard !log.speedLog.isEmpty || !log.heartLog.isEmpty else { return nil }
        return (id, log, r.seconds(at: now).rounded(.down))
    }

    var body: some View {
        if rangeStep, let run = runWithLogs { rangePage(run) } else { mainPage }
    }

    /// 「每条记录管多久」: from minute … to minute for each entry, prefilled until the next entry.
    func rangePage(_ run: (id: String, log: RunDraft, sec: Double)) -> some View {
        let f = model.format, end = Int((run.sec / 60).rounded(.up))
        return DimDialog(theme: t, alwaysScroll: true) {
            HStack {
                Button("‹ 上一步") { rangeStep = false }.font(.system(size: 13)).foregroundStyle(t.accent)
                Spacer(); Text("每条记录管多久").font(.system(size: 17, weight: .semibold)); Spacer()
                Button("跳过") { input { $0.runRanges[run.id] = nil }; Task { await model.finishSession() } }.font(.system(size: 13)).foregroundStyle(t.accent)
                    .accessibilityIdentifier("ranges.skip")
            }
            SubText("按记录的时间先填好了：到下一条为止。单位是分钟，总时长 \(TrainFormat.timer(run.sec))（0–\(end)）。", size: 11)
            if !run.log.speedLog.isEmpty {
                Text("速度 / 坡度").font(.system(size: 13, weight: .semibold))
                ForEach(run.log.speedLog.indices, id: \.self) { i in
                    rangeRow(f.speedEntry(run.log.speedLog[i]), $speedR, i, id: "ranges.speed.\(i)", heart: false)
                }
            }
            if !run.log.heartLog.isEmpty {
                Text("心率").font(.system(size: 13, weight: .semibold))
                ForEach(run.log.heartLog.indices, id: \.self) { i in
                    rangeRow("♥ \(run.log.heartLog[i].bpm)", $heartR, i, id: "ranges.heart.\(i)", heart: true)
                }
            }
            HStack {
                Spacer()
                Button("保存") {
                    if let e = RunRules.checkRanges(speedR, durationSec: run.sec) ?? RunRules.checkRanges(heartR, durationSec: run.sec) {
                        model.toastInSession(e); return
                    }
                    input { $0.runRanges[run.id] = RunRanges(speed: speedR, heart: heartR) }
                    Task { await model.finishSession() }
                }.prpButton(t).accessibilityIdentifier("ranges.save")
            }.padding(.top, 6)
        }
    }

    func rangeRow(_ label: String, _ list: Binding<[MinuteRange]>, _ i: Int, id: String, heart: Bool) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9).padding(.vertical, 8)
                .background(heart ? HealthColors.skipBG : t.soft, in: RoundedRectangle(cornerRadius: 9))
                .foregroundStyle(heart ? HealthColors.warn : t.ink)
            minuteField(Binding(get: { i < list.wrappedValue.count ? list.wrappedValue[i].from : 0 },
                                set: { if i < list.wrappedValue.count { list.wrappedValue[i].from = $0 } }), id: id + ".from")
            Text("–").foregroundStyle(t.muted)
            minuteField(Binding(get: { i < list.wrappedValue.count ? list.wrappedValue[i].to : 0 },
                                set: { if i < list.wrappedValue.count { list.wrappedValue[i].to = $0 } }), id: id + ".to")
            Text(i < list.wrappedValue.count ? "\(max(0, list.wrappedValue[i].to - list.wrappedValue[i].from)) min" : "")
                .font(.system(size: 11)).foregroundStyle(t.muted).frame(width: 46, alignment: .trailing)
        }
    }

    func minuteField(_ v: Binding<Int>, id: String) -> some View {
        TextField("0", text: Binding(get: { "\(v.wrappedValue)" }, set: { v.wrappedValue = Int($0.filter(\.isNumber)) ?? 0 }))
            .keyboardType(.numberPad).multilineTextAlignment(.center).font(.system(size: 14).monospacedDigit())
            .frame(width: 44, height: 34).background(t.paper, in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).stroke(t.line))
            .accessibilityIdentifier(id)
    }

    var mainPage: some View {
        let summary = r.finishSummary(at: now), inp = r.finishInput
        return DimDialog(theme: t, alwaysScroll: true) {
            Text("Finish session?").font(.system(size: 20, weight: .semibold))
            SubText(r.finishHeader(at: now), size: 12)
            ForEach(summary.items, id: \.workoutId) { item in
                VStack(alignment: .leading, spacing: 8) {
                    if let run = item.run, !item.skipped {
                        // mock v4 §2: the timer total and the entry counts; every entry is saved
                        HStack(alignment: .firstTextBaseline) {
                            Text(TrainFormat.timer(run.durationSec)).font(.system(size: 26, weight: .semibold).monospacedDigit())
                                .accessibilityIdentifier("finish.duration")
                            Spacer(); SubText("计时器总时长")
                        }
                        SubText(run.countText, size: 12)
                        NumberBox(label: "距离 km（可选，看跑步机上的数）", value: inp.distanceKm[item.workoutId], placeholder: "例如 5.2",
                                  id: "finish.distance") { v in
                            if let v, RunRules.parseDistance(NumberText.plain(v)) == .invalid { if v > 100 { model.toastInSession("距离需为 0–100 km") }; return }
                            input { $0.distanceKm[item.workoutId] = v.map { ($0 * 100).rounded() / 100 } }
                        }
                    } else if item.skipped {
                        HStack { Text(item.name).font(.system(size: 13, weight: .semibold)); Spacer()
                            StatusPill(text: item.countText, style: .skipped) }
                    } else {
                        DetailRow(left: item.name, right: item.countText)
                        ForEach(item.notes, id: \.title) { n in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(n.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(HealthColors.warn)
                                Text(n.detail).font(.system(size: 12))
                                SubText(n.hint, size: 10)
                            }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(t.soft, in: RoundedRectangle(cornerRadius: 10))
                                .accessibilityIdentifier("finish.note")
                        }
                    }
                    if item.skipped {
                        TextField("Why skipped? (optional)", text: Binding(get: { inp.skipReasons[item.workoutId] ?? "" },
                                                                           set: { v in input { $0.setReason(v, for: item.workoutId) } }))
                            .font(.system(size: 13)).padding(.horizontal, 10).frame(minHeight: 38)
                            .background(t.paper, in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).stroke(t.line))
                            .accessibilityIdentifier("skip.reason.\(item.workoutId)")
                        WrapLayout(spacing: 6, lineSpacing: 6) {
                            ForEach(FinishInput.quickReasons, id: \.self) { q in
                                ChipButton(label: q, selected: inp.skipReasons[item.workoutId] == q, small: true) {
                                    input { $0.toggleQuickReason(q, for: item.workoutId) }
                                }.accessibilityIdentifier("skip.chip.\(q)")
                            }
                        }
                    }
                }
                .padding(item.skipped ? 12 : 0)
                .background(item.skipped ? HealthColors.skipBG.opacity(0.6) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            }
            SubText("保存后 Session → done；有完成记录的项 → done，一组都没做的项 → skipped（原因可不填）", size: 10)
            SubText("感受", size: 11)
            HStack(spacing: 6) {
                ForEach([(Feel.easy, "◡", "轻松"), (.steady, "—", "适中"), (.hard, "ϟ", "吃力")], id: \.0) { f, icon, name in
                    Button { input { $0.feel = f } } label: {
                        VStack(spacing: 4) { Text(icon).font(.system(size: 18)); Text(name).font(.system(size: 11)) }
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(inp.feel == f ? t.lime : t.soft, in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).accessibilityIdentifier("feel.\(f.rawValue)").accessibilityAddTraits(inp.feel == f ? .isSelected : [])
                }
            }
            HStack {
                Spacer()
                Button("Back", action: back).prpButton(t, .ghost).accessibilityIdentifier("finish.back")
                if let run = runWithLogs {
                    Button("下一步 ›") {
                        speedR = RunRules.defaultRanges(run.log.speedLog.map(\.atSec), durationSec: run.sec)
                        heartR = RunRules.defaultRanges(run.log.heartLog.map(\.atSec), durationSec: run.sec)
                        rangeStep = true
                    }.prpButton(t).accessibilityIdentifier("finish.save")
                } else {
                    Button(model.finishing ? "保存中…" : "Save") { Task { await model.finishSession() } }.prpButton(t).disabled(model.finishing).accessibilityIdentifier("finish.save")
                }
            }.padding(.top, 8)
        }
    }
}

/// mock v7 §4: one line above the timer — the time left (tap it to type when stopped), progress, ▶ / ❚❚ and ↺.
struct CountdownRow: View {
    @ObservedObject var model: HealthController
    let r: TrainingRuntime
    let now: Date
    @State private var typing = ""
    @FocusState private var focused: Bool
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, left = r.countdownLeft(at: now), set = r.active.countdown?.setSec
        HStack(spacing: 10) {
            Text("倒计时").font(.system(size: 11, weight: .semibold)).foregroundStyle(t.muted)
            if r.countdownRunning {
                Text(TrainFormat.timer((left ?? 0).rounded(.up))).font(.system(size: 36, weight: .semibold).monospacedDigit())
                    .lineLimit(1).fixedSize().accessibilityIdentifier("countdown.left")
            } else {
                TextField(left.map { TrainFormat.timer($0.rounded(.up)) } ?? "0:00", text: $typing)
                    .font(.system(size: 36, weight: .semibold).monospacedDigit()).keyboardType(.numberPad).focused($focused)
                    .fixedSize().foregroundStyle(left == 0 ? HealthColors.warn : t.ink)
                    .onSubmit { commit() }.onChange(of: focused) { f in if !f { commit() } }
                    .accessibilityIdentifier("countdown.input")
            }
            if let set, let left {
                GeometryReader { g in
                    Capsule().fill(t.soft).overlay(alignment: .leading) { Capsule().fill(t.accent).frame(width: g.size.width * max(0, min(1, left / set))) }
                }.frame(height: 5)
            } else { Spacer() }
            Button { focused = false; commit(); r.countdownRunning ? model.update { $0.pauseCountdown(at: Date()) } : model.update { $0.startCountdown(at: Date()) } } label: {
                Text(r.countdownRunning ? "❚❚" : "▶").font(.system(size: 14)).frame(width: 40, height: 40)
                    .background(r.countdownRunning ? t.soft : t.accent, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(r.countdownRunning ? t.ink : t.paper)
            }.disabled(set == nil && typing.isEmpty).accessibilityIdentifier("countdown.toggle")
            Button { typing = ""; model.update { $0.resetCountdown() } } label: {
                Text("↺").font(.system(size: 15)).frame(width: 40, height: 40).background(t.soft, in: RoundedRectangle(cornerRadius: 12))
            }.disabled(set == nil).accessibilityIdentifier("countdown.reset")
        }
        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 6)
        .background(t.paper, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(t.line))
    }

    func commit() {
        guard !typing.isEmpty else { return }
        model.setCountdown(typing); typing = ""
    }
}

/// mock v7 §4: 「上一次」 of the same run plan — four numbers, 「上次这个时候」, speed and heart lanes on one time axis.
struct LastRunCard: View {
    let v: LastRunView
    let nowSec: Double?
    var heading = "上一次"
    @State private var showList = false
    @EnvironmentObject var app: AppModel
    var body: some View {
        let t = app.theme, total = max(v.durationSec, 1)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(heading).font(.system(size: 10, weight: .semibold)).kerning(1).foregroundStyle(t.muted)
                    Text(v.title).font(.system(size: 15, weight: .semibold))
                }
                Spacer()
            }
            HStack(spacing: 4) {
                stat(v.duration, "时长"); stat(v.distance, "km"); stat(v.avgSpeed, "平均 \(v.speedUnit)"); stat(v.avgHeart, "平均心率", heart: true)
            }
            if let s = nowSec, let at = RunRules.lastRunAt(v, sec: s) {
                HStack(spacing: 8) {
                    Text("⏱ \(Int(s / 60))′").font(.system(size: 11, weight: .bold)).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(t.accent, in: RoundedRectangle(cornerRadius: 7)).foregroundStyle(t.paper)
                    SubText("上次这个时候", size: 11)
                    Spacer()
                    Text(at).font(.system(size: 12, weight: .semibold))
                }.padding(8).background(t.lime, in: RoundedRectangle(cornerRadius: 12)).accessibilityIdentifier("lastRun.now")
            }
            VStack(spacing: 6) {
                lane("速度", v.speed, total, t, heart: false)
                if !v.heart.isEmpty { lane("心率", v.heart, total, t, heart: true) }
                HStack {
                    Spacer().frame(width: 40)
                    ForEach(0..<5) { i in
                        Text("\(Int(total / 60 * Double(i) / 4))′").font(.system(size: 9)).foregroundStyle(t.muted)
                        if i < 4 { Spacer() }
                    }
                }
            }
            Button(showList ? "收起 ▴" : "看每段 ▾") { showList.toggle() }.font(.system(size: 11)).foregroundStyle(t.accent)
            if showList {
                ForEach(Array(v.speed.enumerated()), id: \.offset) { _, s in
                    HStack { SubText("\(Int(s.fromSec / 60))′–\(Int(s.toSec / 60))′", size: 12); Spacer(); Text("\(s.label) \(v.speedUnit)\(s.sub.isEmpty ? "" : " · " + s.sub)").font(.system(size: 12, weight: .semibold)) }
                }
                ForEach(Array(v.heart.enumerated()), id: \.offset) { _, s in
                    HStack { SubText("\(Int(s.fromSec / 60))′–\(Int(s.toSec / 60))′", size: 12); Spacer(); Text("♥ \(s.label)").font(.system(size: 12, weight: .semibold)).foregroundStyle(HealthColors.warn) }
                }
            }
        }
        .padding(14).background(t.paper, in: RoundedRectangle(cornerRadius: 20)).overlay(RoundedRectangle(cornerRadius: 20).stroke(t.line))
        .accessibilityIdentifier("lastRun")
    }

    func stat(_ v: String, _ k: String, heart: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(v).font(.system(size: 17, weight: .semibold).monospacedDigit()).foregroundStyle(heart ? HealthColors.warn : app.theme.ink)
            Text(k).font(.system(size: 9)).foregroundStyle(app.theme.muted)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    func lane(_ name: String, _ segs: [RunSeg], _ total: Double, _ t: Theme, heart: Bool) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.system(size: 10, weight: .semibold)).foregroundStyle(heart ? HealthColors.warn : t.muted).frame(width: 34, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    ForEach(Array(segs.enumerated()), id: \.offset) { _, s in
                        let x = g.size.width * s.fromSec / total, w = max(2, g.size.width * (s.toSec - s.fromSec) / total - 2)
                        let c = heart ? HealthColors.warn.opacity(0.25 + 0.75 * s.level) : t.accent.opacity(0.25 + 0.75 * s.level)
                        VStack(spacing: 0) {
                            Text(s.label).font(.system(size: 11, weight: .bold))
                            if !s.sub.isEmpty { Text(s.sub).font(.system(size: 8)).opacity(0.8) }
                        }
                        .frame(width: w, height: 36).background(c, in: RoundedRectangle(cornerRadius: 7))
                        .foregroundStyle(s.level > 0.5 ? Color.white : t.ink).offset(x: x)
                    }
                    if let n = nowSec, n <= total {
                        Rectangle().fill(t.ink).frame(width: 2, height: 42).offset(x: g.size.width * n / total)
                    }
                }
            }.frame(height: 36)
        }
    }
}
