import XCTest
import WidgetModel

/// The design's example (boards/Widget.png): Friday 11/20, Push, 早 · 午 已记, S$.
func sample(date: String = "2026-11-20") -> WidgetSnapshot {
    WidgetSnapshot(
        mood: "calm", date: date,
        train: .init(date: date, title: "Push", type: "weight", minutes: 55, muscles: ["胸", "肩", "三头"],
                     exercises: [.init(name: "杠铃卧推", sets: "3 × 10 · 40 kg"), .init(name: "上斜哑铃卧推", sets: "3 × 12 · 16 kg"),
                                 .init(name: "绳索夹胸", sets: "3 × 15 · 10 kg")],
                     deeplink: "prp://health/session/s1", done: false),
        diet: .init(mealsLogged: ["breakfast", "lunch"], kcal: 1420, kcalTarget: 2650, protein: [112, 200], carb: [150, 283], fat: [41, 80],
                    deeplink: "prp://health/diet/today"),
        finance: .init(currency: "SGD", today: 10.5, week: 218.4,
                       recent: [.init(tag: "餐", name: "海南鸡饭", amount: -6.5, currency: "SGD"),
                                .init(tag: "购", name: "Amazon 耳机", amount: -59, currency: "USD"),
                                .init(tag: "交", name: "MRT 通勤", amount: -1.8, currency: "SGD"),
                                .init(tag: "娱", name: "电影票", amount: -27, currency: "SGD"),
                                .init(tag: "餐", name: "楼下 Kopi", amount: -2.2, currency: "SGD"),
                                .init(tag: "交", name: "巴士", amount: -4.81, currency: "SGD")],
                       symbols: ["SGD": "S$", "USD": "US$", "CNY": "¥"]),
        tomorrow: .init(date: "2026-11-21", train: .init(date: "2026-11-21", title: "Pull", type: "weight", minutes: 50, muscles: ["背"],
                                                          exercises: [], deeplink: "prp://health/session/s2", done: false),
                        kcalTarget: 2500, protein: 190, carb: 260, fat: 75),
        updatedAt: "2026-11-20T09:00:00+08:00")
}

final class ThemeTests: XCTestCase {
    // README §3: bg, paper, ink, accent, lime, tile, line, muted + card; btnInk = light ink; bar = accent (light) / lime (dark)
    func testCalmLightAndDark() {
        let l = WidgetTheme.of("calm", dark: false)
        XCTAssertEqual([l.bg, l.paper, l.ink, l.accent, l.lime, l.tile, l.line, l.muted, l.card],
                       ["#fffefa", "#fffefa", "#34493e", "#536b4c", "#e0e8ce", "#ecefe5", "#e4e7de", "#5f6a5d", "#536b4c"])
        XCTAssertEqual(l.btnInk, "#34493e"); XCTAssertEqual(l.bar, "#536b4c"); XCTAssertEqual(l.cardText, "#fffefa")
        let d = WidgetTheme.of("calm", dark: true)
        XCTAssertEqual([d.bg, d.paper, d.ink, d.accent, d.lime, d.tile, d.line, d.muted, d.card],
                       ["#1c2520", "#eef2e8", "#eef2e8", "#536b4c", "#e0e8ce", "#28332c", "#2f3d34", "#a9b4a8", "#34493e"])
        XCTAssertEqual(d.btnInk, "#34493e")                        // the light ink
        XCTAssertEqual(d.bar, "#e0e8ce")                           // lime
        XCTAssertEqual(d.cardText, "#fffefa")                      // 深色模式下 paper 取浅色的 paper
    }

    func testAllMoods() {
        XCTAssertEqual(WidgetTheme.moods, ["calm", "bright", "energy", "low", "quiet"])
        XCTAssertEqual(WidgetTheme.of("bright", dark: true).card, "#5a4627")
        XCTAssertEqual(WidgetTheme.of("energy", dark: false).accent, "#b46c4d")
        XCTAssertEqual(WidgetTheme.of("low", dark: true).bg, "#141c25")
        XCTAssertEqual(WidgetTheme.of("quiet", dark: false).btnInk, "#57486b")
        XCTAssertEqual(WidgetTheme.of("quiet", dark: true).cardText, "#fdfbff")
        XCTAssertEqual(WidgetTheme.of(nil, dark: false), WidgetTheme.of("calm", dark: false))      // 没有心情记录时用 calm
        XCTAssertEqual(WidgetTheme.of("angry", dark: true), WidgetTheme.of("calm", dark: true))
        XCTAssertEqual(WidgetTheme.rgb("#536b4c"), [0x53, 0x6b, 0x4c])
    }
}

final class DeepLinkTests: XCTestCase {
    func testLinks() {
        XCTAssertEqual(DeepLink.session("s_1125_1").url.absoluteString, "prp://health/session/s_1125_1")
        XCTAssertEqual(DeepLink.dietToday.url.absoluteString, "prp://health/diet/today")
        XCTAssertEqual(DeepLink.finance.url.absoluteString, "prp://finance")
        XCTAssertEqual(DeepLink.train.url.absoluteString, "prp://health/train")
        for l in [DeepLink.session("s_1125_1"), .dietToday, .finance, .train] { XCTAssertEqual(DeepLink(url: l.url), l) }
        XCTAssertNil(DeepLink(url: URL(string: "https://example.com/finance")!))
        XCTAssertNil(DeepLink(url: URL(string: "prp://health/session/")!))
        XCTAssertNil(DeepLink(url: URL(string: "prp://health/unknown")!))
        XCTAssertEqual(DeepLink(url: URL(string: "prp://finance/")!), .finance)
    }
}

final class SnapshotTests: XCTestCase {
    // README §4's example decodes as is (the extra fields are optional)
    func testReadmeExampleDecodes() throws {
        let json = """
        { "mood": "calm",
          "train": { "date": "2026-11-22", "title": "胸 · 推", "type": "weight", "minutes": 45,
                     "exercises": [{ "name": "杠铃卧推", "sets": "3 × 10 · 40 kg" }], "deeplink": "prp://health/session/<id>" },
          "diet": { "mealsLogged": ["breakfast", "lunch"], "kcal": 1420, "kcalTarget": 2650,
                    "protein": [112, 200], "carb": [150, 283], "fat": [41, 80], "deeplink": "prp://health/diet/today" },
          "finance": { "currency": "SGD", "today": 10.50, "week": 86.12,
                       "recent": [{ "tag": "餐", "name": "海南鸡饭", "amount": -6.50, "currency": "SGD" }] },
          "updatedAt": "2026-11-22T09:00:00+08:00" }
        """
        let s = try WidgetSnapshot.decode(Data(json.utf8))
        XCTAssertEqual(s.train?.title, "胸 · 推")
        XCTAssertEqual(s.diet.protein, [112, 200])
        XCTAssertEqual(s.finance.recent.first?.tag, "餐")
        XCTAssertNil(s.date); XCTAssertNil(s.tomorrow)
    }

    func testRoundTripAndKeys() throws {
        let data = try sample().encoded()
        XCTAssertEqual(try WidgetSnapshot.decode(data), sample())
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(o.keys), ["mood", "date", "train", "diet", "finance", "tomorrow", "updatedAt"])
        let train = try XCTUnwrap(o["train"] as? [String: Any])
        XCTAssertEqual(train["deeplink"] as? String, "prp://health/session/s1")
        XCTAssertEqual((o["diet"] as? [String: Any])?["kcalTarget"] as? Double, 2650)
    }

    // 今天休息: train is null
    func testRestDayEncodesNullTrain() throws {
        var s = sample(); s.train = nil
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: try s.encoded()) as? [String: Any])
        XCTAssertTrue(o["train"] is NSNull)
        XCTAssertNil(try WidgetSnapshot.decode(try s.encoded()).train)
    }

    func testSharedStore() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SharedStore(directory: dir)
        XCTAssertNil(store.read())
        XCTAssertTrue(try store.write(sample()))                      // changed → reload the widget
        XCTAssertEqual(store.read(), sample())
        var later = sample(); later.updatedAt = "2026-11-20T10:00:00+08:00"
        XCTAssertFalse(try store.write(later))                        // only updatedAt differs: nothing to reload
        var changed = sample(); changed.finance.today = 12
        XCTAssertTrue(try store.write(changed))
        XCTAssertEqual(store.read()?.finance.today, 12)
    }
}

final class DisplayTests: XCTestCase {
    func testDesignExample() {
        let v = WidgetDisplay.make(sample(), today: "2026-11-20")
        XCTAssertEqual(v.header, "周五 · 11月20日")
        XCTAssertEqual(v.train.label, "TRAIN · 今天")
        XCTAssertEqual(v.train.title, "Push")
        XCTAssertEqual(v.train.subtitle, "胸 · 肩 · 三头 · 55 min")
        XCTAssertEqual(v.train.button, "开始")
        XCTAssertEqual(v.train.link, "prp://health/session/s1")
        XCTAssertEqual(v.train.rows.map(\.name), ["杠铃卧推", "上斜哑铃卧推", "绳索夹胸"])
        XCTAssertEqual(v.train.rows.map(\.sets), ["3 × 10 · 40 kg", "3 × 12 · 16 kg", "3 × 15 · 10 kg"])
        XCTAssertEqual(v.diet.label, "DIET · 今天")
        XCTAssertEqual(v.diet.meals, "早 · 午 已记")
        XCTAssertEqual(v.diet.kcal, "1,420")
        XCTAssertEqual(v.diet.kcalTarget, "/ 2,650 kcal")
        XCTAssertEqual(v.diet.kcalRatio, 1420.0 / 2650, accuracy: 1e-9)
        XCTAssertEqual(v.diet.macros.map(\.letter), ["P", "C", "F"])
        XCTAssertEqual(v.diet.macros.map(\.eaten), ["112", "150", "41"])
        XCTAssertEqual(v.diet.macros.map(\.target), [" / 200g", " / 283g", " / 80g"])
        XCTAssertEqual(v.diet.macros[0].ratio, 0.56, accuracy: 1e-9)
        XCTAssertEqual(v.diet.link, "prp://health/diet/today")
        XCTAssertEqual(v.finance.label, "FINANCE · 花费")
        XCTAssertEqual(v.finance.today, "S$10.50")
        XCTAssertEqual(v.finance.week, "S$218.40")
        XCTAssertEqual(v.finance.recent.map(\.amount), ["-6.50", "-US$59", "-1.80", "-27.00", "-2.20", "-4.81"])
        XCTAssertEqual(v.finance.link, "prp://finance")
    }

    func testRestDoneAndEmpty() {
        var s = sample()
        s.train = nil
        s.diet = .init(mealsLogged: [], kcal: 0, kcalTarget: nil, protein: [0, nil], carb: [0, nil], fat: [0, nil], deeplink: "prp://health/diet/today")
        s.finance.recent = []
        var v = WidgetDisplay.make(s, today: "2026-11-20")
        XCTAssertEqual(v.train.title, "今天休息")
        XCTAssertEqual(v.train.subtitle, "")
        XCTAssertEqual(v.train.button, "打开")
        XCTAssertEqual(v.train.link, "prp://health/train")
        XCTAssertEqual(v.train.rows, [])
        XCTAssertEqual(v.diet.meals, "还没记录")
        XCTAssertEqual(v.diet.kcal, "0")
        XCTAssertEqual(v.diet.kcalTarget, "/ 未设目标")
        XCTAssertEqual(v.diet.kcalRatio, 0)
        XCTAssertEqual(v.diet.macros[0].target, " / —")
        XCTAssertEqual(v.finance.recent, [])

        s = sample(); s.train?.done = true
        v = WidgetDisplay.make(s, today: "2026-11-20")
        XCTAssertEqual(v.train.subtitle, "胸 · 肩 · 三头 · 55 min · 已完成")
        XCTAssertEqual(v.train.button, "打开")
        XCTAssertEqual(v.train.link, "prp://health/session/s1")
    }

    // 超过目标时进度条满格; 6 餐次的缩写; 原币带符号，非整数保留两位
    func testBarsMealsAndAmounts() {
        var s = sample()
        s.diet.kcal = 3000; s.diet.fat = [95, 80]
        s.diet.mealsLogged = ["dinner", "wakeup", "preWorkout", "breakfast", "postWorkout", "lunch"]
        s.finance.recent = [.init(tag: "购", name: "x", amount: -59.9, currency: "USD"), .init(tag: "其", name: "y", amount: -3, currency: "JPY")]
        let v = WidgetDisplay.make(s, today: "2026-11-20")
        XCTAssertEqual(v.diet.kcalRatio, 1)
        XCTAssertEqual(v.diet.macros[2].ratio, 1)
        XCTAssertEqual(v.diet.kcal, "3,000")
        XCTAssertEqual(v.diet.meals, "起 · 早 · 午 · 练前 · 练后 · 晚 已记")         // older file: no mealsShort
        s.diet.mealsShort = ["起", "早", "夜"]
        XCTAssertEqual(WidgetDisplay.make(s, today: "2026-11-20").diet.meals, "起 · 早 · 夜 已记")
        XCTAssertEqual(v.finance.recent.map(\.amount), ["-US$59.90", "-JPY 3"])       // no symbol known → code
    }

    // 0 点后、App 还没写新数据：用 tomorrow；今天花费归 0；本周周一归 0
    func testAfterMidnight() {
        let v = WidgetDisplay.make(sample(), today: "2026-11-21")
        XCTAssertEqual(v.header, "周六 · 11月21日")
        XCTAssertEqual(v.train.title, "Pull")
        XCTAssertEqual(v.train.subtitle, "背 · 50 min")
        XCTAssertEqual(v.train.link, "prp://health/session/s2")
        XCTAssertEqual(v.diet.meals, "还没记录")
        XCTAssertEqual(v.diet.kcal, "0")
        XCTAssertEqual(v.diet.kcalTarget, "/ 2,500 kcal")
        XCTAssertEqual(v.diet.macros.map(\.target), [" / 190g", " / 260g", " / 75g"])
        XCTAssertEqual(v.finance.today, "S$0.00")
        XCTAssertEqual(v.finance.week, "S$218.40")                    // Saturday: same week
        XCTAssertEqual(v.finance.recent.count, 6)

        var sunday = sample(date: "2026-11-22"); sunday.tomorrow?.date = "2026-11-23"
        XCTAssertEqual(WidgetDisplay.make(sunday, today: "2026-11-23").finance.week, "S$0.00")   // Monday: new week

        var noTomorrow = sample(); noTomorrow.tomorrow = nil                                     // rest tomorrow
        XCTAssertEqual(WidgetDisplay.make(noTomorrow, today: "2026-11-21").train.title, "今天休息")
    }

    // 两天以上没打开 App：不猜计划，提示打开
    func testStale() {
        let v = WidgetDisplay.make(sample(), today: "2026-11-23")
        XCTAssertEqual(v.train.title, "打开 PRP 更新")
        XCTAssertEqual(v.train.button, "打开")
        XCTAssertEqual(v.train.link, "prp://health/train")
        XCTAssertEqual(v.diet.kcalTarget, "/ 未设目标")
        XCTAssertEqual(v.finance.today, "S$0.00")
        XCTAssertEqual(v.finance.week, "S$0.00")                      // Monday 11/23
        XCTAssertEqual(WidgetDisplay.make(sample(), today: "2026-11-22").finance.week, "S$218.40")
        // a README-style snapshot without `date` is taken as today's
        var old = sample(); old.date = nil
        XCTAssertEqual(WidgetDisplay.make(old, today: "2026-11-25").train.title, "Push")
    }

    func testNoData() {
        let v = WidgetDisplay.placeholder(today: "2026-11-20")
        XCTAssertEqual(v.train.title, "打开 PRP 更新")
        XCTAssertEqual(v.finance.today, "—")
    }

    func testNextMidnight() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Singapore")!
        let d = cal.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 21, minute: 5))!
        XCTAssertEqual(WidgetDisplay.nextMidnight(after: d, calendar: cal), cal.date(from: DateComponents(year: 2026, month: 11, day: 21))!)
        XCTAssertEqual(WidgetDisplay.dayString(d, calendar: cal), "2026-11-20")
    }
}
