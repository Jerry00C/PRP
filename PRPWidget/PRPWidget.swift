import WidgetKit
import SwiftUI
import WidgetModel
import WidgetUI

// PRP large widget (icons/icon_pkg/README.md §2). Reads the JSON the App writes to the App Group; never writes.

@main
struct PRPWidgetBundle: WidgetBundle {
    var body: some Widget { PRPLargeWidget() }
}

struct PRPEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct PRPProvider: TimelineProvider {
    func placeholder(in context: Context) -> PRPEntry { PRPEntry(date: Date(), snapshot: .example) }

    func getSnapshot(in context: Context, completion: @escaping (PRPEntry) -> Void) {
        completion(PRPEntry(date: Date(), snapshot: SharedStore.shared.read() ?? (context.isPreview ? .example : nil)))
    }

    /// Now, and again at midnight (「今天 / 本周」 and tomorrow's plan); then WidgetKit asks after the next midnight.
    /// The App reloads the timeline whenever what the widget shows changes.
    func getTimeline(in context: Context, completion: @escaping (Timeline<PRPEntry>) -> Void) {
        let now = Date(), s = SharedStore.shared.read()
        let midnight = WidgetDisplay.nextMidnight(after: now)
        completion(Timeline(entries: [PRPEntry(date: now, snapshot: s), PRPEntry(date: midnight, snapshot: s)],
                            policy: .after(WidgetDisplay.nextMidnight(after: midnight))))
    }
}

struct PRPLargeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PRPLargeWidget", provider: PRPProvider()) { PRPWidgetView(entry: $0) }
            .configurationDisplayName("PRP")
            .description("今天的训练、饮食和花费")
            .supportedFamilies([.systemLarge])
            .contentMarginsDisabled()
    }
}

struct PRPWidgetView: View {
    let entry: PRPEntry
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let today = WidgetDisplay.dayString(entry.date)
        let display = entry.snapshot.map { WidgetDisplay.make($0, today: today) } ?? WidgetDisplay.placeholder(today: today)
        let theme = WidgetTheme.of(display.mood, dark: scheme == .dark)
        LargeWidgetView(display: display, theme: theme) { url, card in
            guard let u = URL(string: url) else { return card }
            return AnyView(Link(destination: u) { card })
        }
        .containerBackground(for: .widget) { Color(hex: theme.bg) }
    }
}

extension WidgetSnapshot {
    /// The design's example (boards/Widget.png), for the widget gallery.
    static let example = WidgetSnapshot(
        mood: "calm", date: nil,
        train: .init(date: "", title: "Push", type: "weight", minutes: 55, muscles: ["胸", "肩", "三头"],
                     exercises: [.init(name: "杠铃卧推", sets: "3 × 10 · 40 kg"), .init(name: "上斜哑铃卧推", sets: "3 × 12 · 16 kg"),
                                 .init(name: "绳索夹胸", sets: "3 × 15 · 10 kg")],
                     deeplink: "prp://health/train", done: false),
        diet: .init(mealsLogged: ["breakfast", "lunch"], kcal: 1420, kcalTarget: 2650, protein: [112, 200], carb: [150, 283], fat: [41, 80],
                    deeplink: "prp://health/diet/today"),
        finance: .init(currency: "SGD", today: 10.5, week: 218.4,
                       recent: [.init(tag: "餐", name: "海南鸡饭", amount: -6.5, currency: "SGD"),
                                .init(tag: "交", name: "MRT 通勤", amount: -1.8, currency: "SGD"),
                                .init(tag: "餐", name: "楼下 Kopi", amount: -2.2, currency: "SGD"),
                                .init(tag: "购", name: "Amazon 耳机", amount: -59, currency: "USD"),
                                .init(tag: "娱", name: "电影票", amount: -27, currency: "SGD"),
                                .init(tag: "交", name: "巴士", amount: -4.81, currency: "SGD")],
                       symbols: ["SGD": "S$", "USD": "US$"]),
        tomorrow: nil, updatedAt: "")
}
