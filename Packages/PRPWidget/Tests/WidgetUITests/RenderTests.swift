import XCTest
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import WidgetModel
import WidgetUI

/// Renders the large widget with the design's example data in every mood, light and dark, at 364 × 382 @2x
/// (to compare with boards/Widget.png, WidgetDark.png, Moods.png). PNGs go to $WIDGET_RENDER_DIR or the temp folder.
@MainActor
final class RenderTests: XCTestCase {
    static func design() -> WidgetSnapshot {
        WidgetSnapshot(
            mood: "calm", date: "2026-11-20",
            train: .init(date: "2026-11-20", title: "Push", type: "weight", minutes: 55, muscles: ["胸", "肩", "三头"],
                         exercises: [.init(name: "杠铃卧推", sets: "3 × 10 · 40 kg"), .init(name: "上斜哑铃卧推", sets: "3 × 12 · 16 kg"),
                                     .init(name: "绳索夹胸", sets: "3 × 15 · 10 kg")],
                         deeplink: "prp://health/session/s1", done: false),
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
            tomorrow: nil, updatedAt: "2026-11-20T09:00:00+08:00")
    }

    var dir: URL {
        let d = ProcessInfo.processInfo.environment["WIDGET_RENDER_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("PRPWidgetRenders")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func render(_ display: WidgetDisplay, mood: String, dark: Bool, size: CGSize = CGSize(width: 364, height: 382), name: String) throws -> CGImage {
        let theme = WidgetTheme.of(mood, dark: dark)
        let view = LargeWidgetView(display: display, theme: theme)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .environment(\.colorScheme, dark ? .dark : .light)
        let r = ImageRenderer(content: view)
        r.scale = 2
        let img = try XCTUnwrap(r.cgImage)
        let url = dir.appendingPathComponent("\(name).png")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, img, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return img
    }

    func testMoodsLightAndDark() throws {
        let d = WidgetDisplay.make(Self.design(), today: "2026-11-20")
        for mood in WidgetTheme.moods {
            for dark in [false, true] {
                let img = try render(d, mood: mood, dark: dark, name: "widget-\(mood)-\(dark ? "dark" : "light")")
                XCTAssertEqual(img.width, 728); XCTAssertEqual(img.height, 764)
            }
        }
        print("renders:", dir.path)
    }

    /// Rest day, nothing logged, no bills; and a smaller widget (scaled down, nothing cut).
    func testEmptyAndSmall() throws {
        var s = Self.design()
        s.train = nil
        s.diet = .init(mealsLogged: [], kcal: 0, kcalTarget: nil, protein: [0, nil], carb: [0, nil], fat: [0, nil], deeplink: "prp://health/diet/today")
        s.finance.recent = []; s.finance.today = 0
        _ = try render(WidgetDisplay.make(s, today: "2026-11-20"), mood: "calm", dark: false, name: "widget-empty")
        let img = try render(WidgetDisplay.make(Self.design(), today: "2026-11-20"), mood: "calm", dark: false,
                             size: CGSize(width: 338, height: 354), name: "widget-small")
        XCTAssertEqual(img.width, 676)
    }
}
