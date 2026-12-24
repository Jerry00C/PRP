import SwiftUI
import HealthModel
import HealthDomain

/// Train page (Spec「Train 页」): Today card, Monday–Sunday week strip, the selected day's sessions and
/// workouts. All copy comes from `TrainBoard`; this view only lays it out.
struct TrainView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: HealthController
    var t: Theme { app.theme }

    var body: some View {
        PageTitle("Train")
        if let page = model.trainPage { content(page) } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
    }

    @ViewBuilder func content(_ page: TrainPage) -> some View {
        TodayCardView(card: page.todayCard, model: model)
        WeekNav(start: model.weekStart, showsRange: model.selectedDate == model.today,
                prev: { model.shiftWeek(-7) }, next: { model.shiftWeek(7) }, toToday: { model.backToToday() })
            .padding(.top, 4)
        HStack(spacing: 7) {
            ForEach(page.cells) { cell in
                DayCellView(cell: cell) { model.select(cell.date) }
            }
        }
        let header = page.header
        HStack {
            Text(header.title).font(.system(size: 17, weight: .semibold)).accessibilityIdentifier("day.title")
            Spacer()
            SubText(header.summary).accessibilityIdentifier("day.summary")
            if model.selectedDate >= model.today {                       // 只能建在今天及以后 (mock v3 §2)
                Button("＋ 训练") { model.newSessionDate = model.selectedDate }.prpButton(t, .light, small: true)
                    .accessibilityIdentifier("train.newSession")
            }
        }.padding(.top, 6)
        let cards = page.sessions
        if cards.isEmpty { Card(theme: t) { SubText(page.emptyDay, size: 13) } }
        ForEach(cards) { SessionCardView(card: $0, model: model) }
    }
}

struct TodayCardView: View {
    let card: TodayCard
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let sub = card.complete ? t.accent : t.lime
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(card.dateLabel).font(.system(size: 12)).foregroundStyle(sub)
                Spacer()
                if card.complete {
                    Text("✓").font(.system(size: 12)).frame(width: 24, height: 24).background(t.accent, in: Circle()).foregroundStyle(t.paper)
                }
            }
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    if let tags = card.typeTags { KindTag(text: tags, color: sub) }
                    Text(card.heading).font(.system(size: 22, weight: .medium)).accessibilityIdentifier("train.today.heading")
                    if card.action != .sessions {
                        Text(card.line).font(.system(size: 12)).foregroundStyle(sub).accessibilityIdentifier("train.today.list")
                    }
                }
                Spacer(minLength: 0)
                switch card.action {
                case .sessions:
                    EmptyView()
                case .allDone:
                    Text("✓ 全部完成").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 15).padding(.vertical, 12)
                        .background(t.accent, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(t.paper)
                case .importPlan:
                    Button("Import ↑") { app.openImport() }.prpButton(t, .light).accessibilityIdentifier("train.import")
                }
            }
            if card.action == .sessions {
                // mock v4 §3: one row per session, each with its own button — any order
                VStack(spacing: 8) {
                    ForEach(card.rows) { row in
                        HStack {
                            Text(row.label + (row.action == .done ? " ✓" : row.action == .resume ? " ●" : ""))
                                .font(.system(size: 13)).lineLimit(1).accessibilityIdentifier("train.row.\(row.id)")
                            Spacer(minLength: 8)
                            switch row.action {
                            case .start:
                                Button("▶ Start") { model.start(row.id) }.prpButton(t, .light, small: true).accessibilityIdentifier("train.start.\(row.id)")
                            case .resume:
                                Button("Resume ↗") { model.resume() }.prpButton(t, .light, small: true).accessibilityIdentifier("train.resume")
                            case .record:
                                Button(model.state.session(row.id)?.status == .done ? "改记录" : "记录") { model.openYogaRecord(row.id) }
                                    .prpButton(t, .light, small: true).accessibilityIdentifier("train.record.\(row.id)")
                            case .wait(let w):
                                Text(w).font(.system(size: 12)).foregroundStyle(sub)
                            case .done:
                                EmptyView()
                            }
                        }
                    }
                }
            }
            if let next = card.next { Text(next).font(.system(size: 12)).foregroundStyle(sub).padding(.top, 4) }
        }.padding(21).frame(maxWidth: .infinity, alignment: .leading)
            .background(card.complete ? t.lime : t.ink, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(card.complete ? t.accent : .clear))
            .foregroundStyle(card.complete ? t.ink : t.paper)
    }
}

extension CardStatus {
    var pill: StatusPill.Style {
        switch self { case .planned: .planned; case .inProgress: .progress; case .done: .done; case .skipped: .skipped }
    }
}

struct SessionCardView: View {
    let card: SessionCard
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    KindTag(text: card.tag, color: t.muted)
                    Text(card.title).font(.system(size: 17, weight: .semibold)).accessibilityIdentifier("session.title.\(card.id)")
                    Text(card.info).font(.system(size: 11)).foregroundStyle(t.muted).accessibilityIdentifier("session.info.\(card.id)")
                    if card.edited {
                        Text("✎ 手动修改过").font(.system(size: 10, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 3)
                            .background(HealthColors.carbBG, in: Capsule()).foregroundStyle(HealthColors.carbFG)
                            .accessibilityIdentifier("session.edited.\(card.id)")
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 8) {
                    StatusPill(text: card.status.label, style: card.status.pill)
                    if card.editable {
                        Button("编辑") { model.editSession(card.id) }.prpButton(t, .ghost, small: true).accessibilityIdentifier("session.edit.\(card.id)")
                    }
                    if let w = card.waiting { SubText(w, size: 10).accessibilityIdentifier("session.waiting.\(card.id)") }
                    if let b = card.button {
                        Button(b == .resume ? "Resume ↗" : "Start ↗") { model.start(card.id) }       // Start, or Resume (any day's, 2026-12-14)
                            .prpButton(t, b == .resume ? .ghost : .light, small: true).accessibilityIdentifier("session.start.\(card.id)")
                    }
                }
            }.padding(.horizontal, 2)
            if card.yoga { YogaVideoView(card: card, video: card.video, model: model) }
            ForEach(card.workouts) { WorkoutCardView(card: $0, sessionDone: card.status == .done) }
        }.padding(.bottom, 14)
    }
}

/// Yoga (mock v4 §1): the video (or 没有视频), 「在 YouTube 打开」 and 「记录」 / 「改记录」; after recording, the record and note.
struct YogaVideoView: View {
    let card: SessionCard
    let video: VideoLine?
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    @Environment(\.openURL) private var openURL
    var t: Theme { app.theme }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text(video == nil ? "—" : "▶").font(.system(size: 14)).frame(width: 64, height: 40).background(t.ink, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(t.paper)
                VStack(alignment: .leading, spacing: 2) {
                    if let video {
                        Text(video.title).font(.system(size: 13, weight: .semibold)).accessibilityIdentifier("yoga.video.\(card.id)")
                        SubText(video.detail, size: 11)
                    } else {
                        Text("没有视频").font(.system(size: 13, weight: .semibold)).accessibilityIdentifier("yoga.novideo.\(card.id)")
                        SubText("自己练 · 编辑里可以加视频", size: 11)
                    }
                }
                Spacer(minLength: 0)
            }.padding(10).background(t.soft, in: RoundedRectangle(cornerRadius: 14))
            if let r = card.record {
                Text(r).font(.system(size: 12, weight: .medium)).accessibilityIdentifier("yoga.record.\(card.id)")
                if let n = card.note { Text("“\(n)”").font(.system(size: 12)).foregroundStyle(t.ink).lineLimit(4) }
            }
            HStack(spacing: 8) {
                if let video {
                    Button("在 YouTube 打开 ↗") { if let u = URL(string: video.url) { openURL(u) } }
                        .prpButton(t, .ghost, small: true, block: card.status != .done).accessibilityIdentifier("yoga.open.\(card.id)")
                }
                if card.canRecord {
                    Button(card.status == .done ? "改记录" : "记录") { model.openYogaRecord(card.id) }
                        .prpButton(t, card.status == .done ? .ghost : .primary, small: true, block: card.status != .done)
                        .accessibilityIdentifier("yoga.record.open.\(card.id)")
                }
            }
            if card.status != .done && !card.canRecord { SubText("到这一天才能记录", size: 10) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(t.paper, in: RoundedRectangle(cornerRadius: 20)).overlay(RoundedRectangle(cornerRadius: 20).stroke(t.line))
    }
}

/// 「记录」: 完成 / 没做完, 感受, 备注 (mock v4 §1). The same dialog changes a record.
struct YogaRecordDialog: View {
    @ObservedObject var model: HealthController
    @State var draft: YogaRecordDraft
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let s = model.state.session(draft.sessionId)
        DimDialog(theme: t, alwaysScroll: true) {
            HStack {
                Text(s?.title ?? "Yoga").font(.system(size: 20, weight: .semibold))
                Spacer(); StatusPill(text: HealthDate.short(s?.date ?? ""), style: .planned)
            }
            if let v = s?.video { SubText("▶ \(v.title) · \(v.durationMin) min", size: 12) }
            SubText("完成了吗", size: 11)
            HStack(spacing: 6) {
                ForEach([(true, "✓ 完成"), (false, "没做完")], id: \.0) { v, name in
                    ChipButton(label: name, selected: draft.completed == v) { draft.completed = v }
                        .accessibilityIdentifier("yoga.completed.\(v)")
                }
            }
            SubText("感受", size: 11)
            HStack(spacing: 6) {
                ForEach([(Feel.easy, "轻松"), (.steady, "适中"), (.hard, "吃力")], id: \.0) { f, name in
                    ChipButton(label: name, selected: draft.feel == f) { draft.feel = draft.feel == f ? nil : f }
                        .accessibilityIdentifier("yoga.feel.\(f.rawValue)")
                }
            }
            SubText("备注（可选，最多 500 字）", size: 11)
            TextField("例如 髋还是有点紧", text: $draft.note, axis: .vertical).lineLimit(3...8).font(.system(size: 13))
                .padding(10).background(t.paper, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(t.line))
                .accessibilityIdentifier("yoga.note")
            if draft.note.count > YogaRules.maxNote { SubText("\(draft.note.count)/500", size: 10).foregroundStyle(HealthColors.warn) }
            HStack {
                Spacer()
                Button("取消") { model.yogaRecord = nil }.prpButton(t, .ghost)
                Button("保存") { model.saveYogaRecord(draft) }.prpButton(t).accessibilityIdentifier("yoga.save")
            }.padding(.top, 6)
        }
    }
}

struct WorkoutCardView: View {
    let card: WorkoutCard
    let sessionDone: Bool
    @EnvironmentObject var app: AppModel
    var t: Theme { app.theme }
    var body: some View {
        let skipped = card.status == .skipped, done = card.status == .done
        VStack(alignment: .leading, spacing: 6) {
            HStack { KindTag(text: card.tag, color: t.muted); Spacer(); StatusPill(text: card.status.label, style: card.status.pill) }
            Text(card.title).font(.system(size: 16, weight: .semibold)).strikethrough(skipped)
            if !card.supersetRows.isEmpty {
                ForEach(card.supersetRows, id: \.tag) { row in
                    HStack(alignment: .top, spacing: 8) {
                        Text(row.tag).font(.system(size: 10, weight: .semibold)).padding(.horizontal, 6).padding(.vertical, 3)
                            .background(t.lime, in: RoundedRectangle(cornerRadius: 7)).foregroundStyle(t.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title).font(.system(size: 13, weight: .medium))
                            SubText(row.detail, size: 11)
                        }
                    }
                }
                if let f = card.supersetFooter { SubText(f, size: 11) }
            } else {
                if let v = card.variant { SubText(v, size: 12) }
                if let s = card.setting { Text(s).font(.system(size: 13)) }
                if !card.segments.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(card.segments.enumerated()), id: \.offset) { SubText($0.element, size: 11) }
                    }
                }
            }
            if done || skipped {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    SubText(done ? "实际" : "原因", size: 11)
                    Text((done ? card.actual : card.reason) ?? "").font(.system(size: 12, weight: .medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.top, 10).overlay(alignment: .top) { t.line.frame(height: 1) }.padding(.top, 2)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading)
        .background(done ? t.soft : t.paper, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(t.line))
        .overlay(alignment: .leading) { (sessionDone ? t.accent : t.line).frame(width: 3).padding(.vertical, 14) }
        .opacity(skipped ? 0.78 : 1).padding(.leading, 10)
        .accessibilityElement(children: .combine).accessibilityIdentifier("workout.\(card.id)")
    }
}

/// Diet and Mine are built in steps 4 and 5.
struct ComingNextView: View {
    let title: String
    let note: String
    @EnvironmentObject var app: AppModel
    var body: some View {
        PageTitle(title)
        Card(theme: app.theme) { SubText(note, size: 13) }
    }
}
