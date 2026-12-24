import SwiftUI
import HealthModel
import HealthDomain

/// mock v7 §3: at the bottom of an exercise page — folded: how many times, 「上次 · 最好」; open: 4 cards at a time
/// (this variant and the exercise's other variants together, newest first), the tabs sort the loaded cards.
struct ExerciseHistoryView: View {
    @ObservedObject var model: HealthController
    /// The page's variants (a superset has several; a tab per member).
    let exerciseIds: [String]
    let sessionId: String
    @State private var open = false
    @State private var limit = 4
    @State private var tab = 0                 // 0 全部 · 1 这个变体 · 2 其他变体
    @State private var member = 0
    @EnvironmentObject var app: AppModel

    var body: some View {
        let t = app.theme, s = model.state
        let id = exerciseIds[min(member, exerciseIds.count - 1)]
        let exclude = [URLQueryItem(name: "exclude", value: sessionId)]
        Remote(model, "v1/health/exercises/\(id)/history/fold", exclude, as: HistoryFold?.self) { fold in
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } label: {
                HStack(spacing: 12) {
                    Text("↺").font(.system(size: 16)).frame(width: 34, height: 34).background(t.lime, in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("历史记录").font(.system(size: 14, weight: .semibold)).foregroundStyle(t.ink)
                        SubText(fold?.text ?? "还没有记录", size: 11)
                    }
                    Spacer()
                    Text(open ? "收起 ▴" : "\(fold?.count ?? 0) 次 ›").font(.system(size: 12, weight: .semibold)).foregroundStyle(t.accent)
                }.padding(12).background(t.paper, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(t.line))
            }.buttonStyle(.plain).accessibilityIdentifier("history.toggle")
            if open {
                if exerciseIds.count > 1 {
                    Segmented(theme: t, options: exerciseIds.indices.map { ($0, "A\($0 + 1) · " + (s.exercise(exerciseIds[$0]).flatMap { s.category($0.categoryId)?.name } ?? "")) },
                              selection: Binding(get: { member }, set: { member = $0; limit = 4 }))
                }
                Remote(model, "v1/health/exercises/\(id)/history", exclude + [URLQueryItem(name: "limit", value: String(limit))],
                       as: HistoryPage.self) { page in
                let mine = page.cards.filter(\.isThisVariant).count
                Segmented(theme: t, options: [(0, "全部 · \(page.cards.count)"), (1, "这个变体 · \(mine)"), (2, "其他变体 · \(page.cards.count - mine)")],
                          selection: $tab).accessibilityIdentifier("history.tabs")
                let cards = page.cards.filter { tab == 0 || (tab == 1) == $0.isThisVariant }
                if cards.isEmpty { SubText(page.cards.isEmpty ? "还没有记录" : "这几次里没有", size: 12).padding(.vertical, 6) }
                ForEach(cards) { c in card(c, t) }
                if page.hasMore {
                    Button("更多 · 再 4 次") { limit += 4 }.prpButton(t, .ghost, block: true).accessibilityIdentifier("history.more")
                }
                }
            }
        }
        }
        .onChange(of: exerciseIds) { _ in open = false; limit = 4; tab = 0; member = 0 }
    }

    func card(_ c: HistoryCard, _ t: Theme) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 1) {
                Text(c.day).font(.system(size: 22, weight: .semibold))
                Text(c.month).font(.system(size: 9)).foregroundStyle(t.muted)
                Text(c.weekday).font(.system(size: 9)).foregroundStyle(t.muted)
            }.frame(width: 44)
            Rectangle().fill(t.line).frame(width: 1)
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(c.variant).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                        .padding(.horizontal, 9).padding(.vertical, 2)
                        .background(c.isThisVariant ? t.accent : t.soft, in: Capsule()).foregroundStyle(c.isThisVariant ? t.paper : t.muted)
                    Spacer()
                    if c.skipReason != nil { SubText("跳过", size: 10) } else if let fe = c.feel { feelChip(fe, t) }
                }
                if let r = c.skipReason { SubText(r, size: 11) }
                if !c.sets.isEmpty {
                    SetChipsGrid(items: c.sets.map { ($0.text, $0.best) }, theme: t)
                }
                if !c.summary.isEmpty { SubText(c.summary, size: 10) }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(t.paper, in: RoundedRectangle(cornerRadius: 16)).opacity(c.skipReason == nil ? 1 : 0.6)
        .accessibilityElement(children: .combine).accessibilityIdentifier("history.card.\(c.id)")
    }

    func feelChip(_ f: Feel, _ t: Theme) -> some View {
        let (name, bg, fg): (String, Color, Color) = switch f {
        case .easy: ("轻松", Color(red: 0.89, green: 0.93, blue: 0.86), Color(red: 0.31, green: 0.42, blue: 0.27))
        case .steady: ("适中", Color(red: 0.96, green: 0.93, blue: 0.84), Color(red: 0.53, green: 0.41, blue: 0.17))
        case .hard: ("吃力", Color(red: 0.96, green: 0.89, blue: 0.85), Color(red: 0.65, green: 0.36, blue: 0.24))
        }
        return Text(name).font(.system(size: 10)).padding(.horizontal, 8).padding(.vertical, 2).background(bg, in: Capsule()).foregroundStyle(fg)
    }
}

/// Small wrapping chips (the sets of one training).
struct SetChipsGrid: View {
    let items: [(String, Bool)]
    let theme: Theme
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 4)], alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, x in
                Text(x.0).font(.system(size: 11, weight: x.1 ? .bold : .regular).monospacedDigit())
                    .padding(.horizontal, 7).padding(.vertical, 3).frame(minWidth: 52)
                    .background(x.1 ? theme.lime : theme.soft, in: RoundedRectangle(cornerRadius: 7))
            }
        }
    }
}
