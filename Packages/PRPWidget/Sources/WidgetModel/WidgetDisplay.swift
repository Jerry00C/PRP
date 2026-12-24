import Foundation

/// Everything the large widget shows, as text (README §2, boards/Widget.png). Picks the right day: the snapshot's
/// own day; after midnight its `tomorrow`; two or more days later it asks to open the App.
public struct WidgetDisplay: Equatable, Sendable {
    public var header: String            // 「周五 · 11月20日」
    public var mood: String
    public var train: TrainCard
    public var diet: DietCard
    public var finance: FinanceCard

    public struct Row: Equatable, Sendable {
        public var name: String
        public var sets: String
        public init(name: String, sets: String) { self.name = name; self.sets = sets }
    }

    public struct TrainCard: Equatable, Sendable {
        public var label = "TRAIN · 今天"
        public var title: String
        public var subtitle: String
        public var button: String
        public var link: String
        public var rows: [Row]
    }

    public struct MacroCell: Equatable, Sendable {
        public var letter: String
        public var eaten: String          // 「112」
        public var target: String         // 「 / 200g」
        public var ratio: Double
    }

    public struct DietCard: Equatable, Sendable {
        public var label = "DIET · 今天"
        public var meals: String          // 「早 · 午 已记」/「还没记录」
        public var kcal: String
        public var kcalTarget: String     // 「/ 2,650 kcal」
        public var kcalRatio: Double
        public var macros: [MacroCell]
        public var link: String
    }

    public struct RecentRow: Equatable, Sendable { public var tag: String; public var name: String; public var amount: String }

    public struct FinanceCard: Equatable, Sendable {
        public var label = "FINANCE · 花费"
        public var today: String
        public var week: String
        public var recent: [RecentRow]
        public var link: String
    }

    static let mealOrder = ["wakeup", "breakfast", "lunch", "preWorkout", "postWorkout", "dinner"]
    static let mealShort = ["wakeup": "起", "breakfast": "早", "lunch": "午", "preWorkout": "练前", "postWorkout": "练后", "dinner": "晚"]
    static let typeCN = ["weight": "力量", "yoga": "瑜伽", "run": "跑步"]
    static let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    public static func make(_ s: WidgetSnapshot, today: String) -> WidgetDisplay {
        let day = s.date ?? today
        let gap = max(0, days(from: day, to: today))
        let tomorrow = gap == 1 ? s.tomorrow.flatMap { $0.date == today ? $0 : nil } : nil

        let train: TrainCard
        let diet: DietCard
        switch gap {
        case 0:
            train = trainCard(s.train)
            diet = dietCard(s.diet)
        case 1:
            train = trainCard(tomorrow?.train)
            diet = dietCard(.init(mealsLogged: [], kcal: 0, kcalTarget: tomorrow?.kcalTarget, protein: [0, tomorrow?.protein],
                                  carb: [0, tomorrow?.carb], fat: [0, tomorrow?.fat], deeplink: s.diet.deeplink))
        default:
            train = stale
            diet = dietCard(.init(mealsLogged: [], kcal: 0, kcalTarget: nil, protein: [0, nil], carb: [0, nil], fat: [0, nil],
                                  deeplink: s.diet.deeplink))
        }
        let f = s.finance
        let sameWeek = monday(day) == monday(today)
        let money = { (v: Double) in sym(f.currency, f.symbols) + number(v, decimals: 2) }
        let finance = FinanceCard(today: money(gap == 0 ? f.today : 0), week: money(sameWeek ? f.week : 0),
                                  recent: f.recent.prefix(6).map { RecentRow(tag: $0.tag, name: $0.name, amount: amount($0, base: f)) },
                                  link: "prp://finance")
        return WidgetDisplay(header: header(today), mood: s.mood, train: train, diet: diet, finance: finance)
    }

    /// No snapshot yet (the App has not run since the widget was added).
    public static func placeholder(today: String) -> WidgetDisplay {
        WidgetDisplay(header: header(today), mood: "calm", train: stale,
                      diet: dietCard(.init(mealsLogged: [], kcal: 0, kcalTarget: nil, protein: [0, nil], carb: [0, nil], fat: [0, nil],
                                           deeplink: "prp://health/diet/today")),
                      finance: FinanceCard(today: "—", week: "—", recent: [], link: "prp://finance"))
    }

    static let stale = TrainCard(title: "打开 PRP 更新", subtitle: "", button: "打开", link: "prp://health/train", rows: [])

    static func trainCard(_ t: WidgetSnapshot.Train?) -> TrainCard {
        guard let t else { return TrainCard(title: "今天休息", subtitle: "", button: "打开", link: "prp://health/train", rows: []) }
        var parts = (t.muscles ?? []).isEmpty ? [typeCN[t.type] ?? t.type] : Array(t.muscles!.prefix(3))
        if let m = t.minutes { parts.append("\(m) min") }
        if t.done == true { parts.append("已完成") }
        return TrainCard(title: t.title, subtitle: parts.joined(separator: " · "), button: t.done == true ? "打开" : "开始",
                         link: t.deeplink, rows: t.exercises.prefix(3).map { Row(name: $0.name, sets: $0.sets) })
    }

    static func dietCard(_ d: WidgetSnapshot.Diet) -> DietCard {
        let logged = d.mealsShort ?? mealOrder.filter { d.mealsLogged.contains($0) }.compactMap { mealShort[$0] }
        func cell(_ letter: String, _ v: [Double?]) -> MacroCell {
            let eaten = v.first.flatMap { $0 } ?? 0
            let target = v.count > 1 ? v[1] : nil
            return MacroCell(letter: letter, eaten: number(eaten, decimals: 0),
                             target: target.map { " / \(number($0, decimals: 0))g" } ?? " / —",
                             ratio: ratio(eaten, target))
        }
        let t = d.kcalTarget.flatMap { $0 > 0 ? $0 : nil }
        return DietCard(meals: logged.isEmpty ? "还没记录" : logged.joined(separator: " · ") + " 已记",
                        kcal: number(d.kcal, decimals: 0),
                        kcalTarget: t.map { "/ \(number($0, decimals: 0)) kcal" } ?? "/ 未设目标",
                        kcalRatio: ratio(d.kcal, t), macros: [cell("P", d.protein), cell("C", d.carb), cell("F", d.fat)],
                        link: d.deeplink)
    }

    /// Full bar once over the target.
    static func ratio(_ v: Double, _ target: Double?) -> Double {
        guard let target, target > 0 else { return 0 }
        return min(1, max(0, v / target))
    }

    /// Same currency as 钱袋's: the number only (-6.50); another one: its symbol, whole amounts without .00 (-US$59).
    static func amount(_ r: WidgetSnapshot.Recent, base: WidgetSnapshot.Finance) -> String {
        let sign = r.amount < 0 ? "-" : ""
        let v = abs(r.amount)
        if r.currency == base.currency { return sign + number(v, decimals: 2) }
        let whole = (v * 100).rounded() == (v.rounded() * 100)
        return sign + sym(r.currency, base.symbols) + number(v, decimals: whole ? 0 : 2)
    }

    static func sym(_ code: String, _ symbols: [String: String]?) -> String { symbols?[code] ?? "\(code) " }

    /// 「1,420」「10.50」.
    static func number(_ v: Double, decimals: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US")
        f.minimumFractionDigits = decimals; f.maximumFractionDigits = decimals; f.roundingMode = .halfUp
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }

    // MARK: dates (local YYYY-MM-DD)

    static var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }

    static func date(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    static func days(from a: String, to b: String) -> Int {
        guard let x = date(a), let y = date(b) else { return 0 }
        return utc.dateComponents([.day], from: x, to: y).day ?? 0
    }

    /// Monday of that week (weeks run Monday–Sunday).
    static func monday(_ s: String) -> String {
        guard let d = date(s) else { return s }
        let wd = (utc.component(.weekday, from: d) + 5) % 7          // Monday = 0
        return dayString(utc.date(byAdding: .day, value: -wd, to: d)!, calendar: utc)
    }

    /// 「周五 · 11月20日」.
    public static func header(_ s: String) -> String {
        guard let d = date(s) else { return s }
        let wd = (utc.component(.weekday, from: d) + 5) % 7
        let c = utc.dateComponents([.month, .day], from: d)
        return "\(weekdays[wd]) · \(c.month!)月\(c.day!)日"
    }

    public static func dayString(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// The widget's timeline refreshes once at the next midnight (「今天 / 本周」).
    public static func nextMidnight(after d: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: d)!)
    }
}
