import SwiftUI
import WidgetModel

// The large widget (icons/icon_pkg/boards/Widget.html, 364 × 382 pt): header, Train → Diet → Finance.
// Sizes, paddings and colours follow the board; Inter is replaced by the system font (SF + PingFang).

extension Color {
    /// "#536b4c".
    public init(hex: String, opacity: Double = 1) {
        let c = WidgetTheme.rgb(hex)
        self.init(.sRGB, red: Double(c[0]) / 255, green: Double(c[1]) / 255, blue: Double(c[2]) / 255, opacity: opacity)
    }
}

/// The PRP mark: accent square, lime outer diamond, light-paper inner diamond (as the App icon).
public struct PRPMark: View {
    let theme: WidgetTheme
    public init(theme: WidgetTheme) { self.theme = theme }
    public var body: some View {
        Canvas { ctx, size in
            let u = size.width / 1024
            func d(_ pts: [(CGFloat, CGFloat)]) -> Path {
                var p = Path(); p.move(to: CGPoint(x: pts[0].0 * u, y: pts[0].1 * u))
                for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.0 * u, y: q.1 * u)) }
                p.closeSubpath(); return p
            }
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 228 * u), with: .color(Color(hex: theme.accent)))
            ctx.stroke(d([(512, 200), (824, 512), (512, 824), (200, 512)]), with: .color(Color(hex: theme.lime)),
                       style: StrokeStyle(lineWidth: 80 * u, lineJoin: .round))
            ctx.fill(d([(512, 384), (640, 512), (512, 640), (384, 512)]), with: .color(Color(hex: theme.cardText)))
        }
    }
}

/// Lays the widget out at the design size and scales it down evenly when the real widget is smaller.
public struct LargeWidgetView: View {
    let display: WidgetDisplay
    let theme: WidgetTheme
    /// Wraps each card in a link (the widget passes `Link`; renders pass nothing).
    let link: (String, AnyView) -> AnyView

    public static let designSize = CGSize(width: 364, height: 382)

    public init(display: WidgetDisplay, theme: WidgetTheme, link: @escaping (String, AnyView) -> AnyView = { _, v in v }) {
        self.display = display; self.theme = theme; self.link = link
    }

    public var body: some View {
        GeometryReader { g in
            let s = min(1, g.size.height / Self.designSize.height, g.size.width / Self.designSize.width)
            content
                .frame(width: g.size.width / s, height: g.size.height / s, alignment: .top)
                .scaleEffect(s, anchor: .topLeading)
        }
        .background(Color(hex: theme.bg))
    }

    var ink: Color { Color(hex: theme.ink) }
    var muted: Color { Color(hex: theme.muted) }
    var lime: Color { Color(hex: theme.lime) }

    var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            link(display.train.link, AnyView(train))
            link(display.diet.link, AnyView(diet))
            link(display.finance.link, AnyView(finance))
            Spacer(minLength: 0)
        }
        .padding(.top, 12).padding(.horizontal, 14).padding(.bottom, 14)
        .foregroundStyle(ink)
    }

    // MARK: header

    var header: some View {
        HStack {
            HStack(spacing: 6) {
                PRPMark(theme: theme).frame(width: 16, height: 16)
                Text("PRP").font(.system(size: 11, weight: .bold)).tracking(2)
            }
            Spacer()
            Text(display.header).font(.system(size: 11)).foregroundStyle(muted)
        }
        .frame(height: 16).padding(.horizontal, 2)
    }

    static func label(_ s: String, _ c: Color) -> some View {
        Text(s).font(.system(size: 9, weight: .bold)).tracking(1.6).foregroundStyle(c).lineLimit(1)
    }

    // MARK: Train (card background)

    /// With no exercises (今天休息 / 打开 PRP 更新) the card keeps its full height and the title sits in its centre.
    var train: some View {
        let t = display.train, text = Color(hex: theme.cardText), empty = t.rows.isEmpty
        let rows = empty ? Array(repeating: WidgetDisplay.Row(name: " ", sets: " "), count: 3) : t.rows
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Self.label(t.label, lime)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(t.title).font(.system(size: 19, weight: .semibold)).lineLimit(1).layoutPriority(1)
                        Text(t.subtitle).font(.system(size: 10)).foregroundStyle(lime).lineLimit(1)
                    }
                    .opacity(empty ? 0 : 1)
                }
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Text(t.button).font(.system(size: 11, weight: .semibold))
                    Arrow().stroke(Color(hex: theme.btnInk), style: StrokeStyle(lineWidth: 2.4 * 11 / 24, lineCap: .round, lineJoin: .round))
                        .frame(width: 11, height: 11)
                }
                .foregroundStyle(Color(hex: theme.btnInk))
                .padding(.vertical, 7).padding(.horizontal, 12)
                .background(lime, in: Capsule())
            }
            VStack(spacing: 2) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 8) {
                        Circle().strokeBorder(lime, lineWidth: 1.5).frame(width: 6, height: 6)
                        Text(r.name).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                        Text(r.sets).foregroundStyle(lime).monospacedDigit().lineLimit(1).fixedSize()
                    }
                    .font(.system(size: 11)).frame(height: 15)
                }
            }
            .padding(.top, 8)
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.18)).frame(height: 1) }
            .opacity(empty ? 0 : 1)                                       // keeps the height
        }
        .foregroundStyle(text)
        .padding(.vertical, 10).padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            if empty { Text(t.title).font(.system(size: 19, weight: .semibold)).foregroundStyle(text).lineLimit(1) }
        }
        .background(Color(hex: theme.card), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: Diet (tile background, track = bg)

    var diet: some View {
        let d = display.diet, track = Color(hex: theme.bg), bar = Color(hex: theme.bar)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Self.label(d.label, muted).frame(maxWidth: .infinity, alignment: .leading)
                Text(d.meals).font(.system(size: 10)).foregroundStyle(muted).lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(d.kcal).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    Text(d.kcalTarget).font(.system(size: 9)).foregroundStyle(muted).monospacedDigit()
                }
                .lineLimit(1).fixedSize()
            }
            Bar(ratio: d.kcalRatio, height: 6, radius: 3, track: track, fill: bar)
            HStack(spacing: 12) {
                ForEach(Array(d.macros.enumerated()), id: \.offset) { _, m in
                    VStack(spacing: 3) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(m.letter).foregroundStyle(muted)
                            Spacer(minLength: 2)
                            (Text(m.eaten).fontWeight(.semibold) + Text(m.target).foregroundColor(muted)).monospacedDigit().lineLimit(1)
                        }
                        .font(.system(size: 10))
                        Bar(ratio: m.ratio, height: 3, radius: 2, track: track, fill: bar.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: theme.tile), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: Finance (line border)

    var finance: some View {
        let f = display.finance, tile = Color(hex: theme.tile)
        let left = Array(f.recent.prefix(3)), right = Array(f.recent.dropFirst(3).prefix(3))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Self.label(f.label, muted).frame(maxWidth: .infinity, alignment: .leading)
                chip("今天", f.today, tile)
                chip("本周", f.week, tile)
            }
            HStack(alignment: .top, spacing: 14) {
                column(left, tile)
                column(right, tile)
            }
            .frame(height: 64, alignment: .top)                          // same height with no bills
        }
        .padding(.vertical, 9).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            // Same size as the Train card's 「今天休息」, centred in the card.
            if f.recent.isEmpty { Text("还没有支出").font(.system(size: 19, weight: .semibold)).foregroundStyle(muted).lineLimit(1) }
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color(hex: theme.line), lineWidth: 1))
    }

    func chip(_ label: String, _ value: String, _ bg: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label).font(.system(size: 9)).foregroundStyle(muted)
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit()
        }
        .lineLimit(1).fixedSize()
        .padding(.vertical, 4).padding(.horizontal, 8)
        .background(bg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    /// One column of the 2 × 3 grid (filled column first, rows 20 pt, 2 pt apart).
    func column(_ rows: [WidgetDisplay.RecentRow], _ tile: Color) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                HStack(spacing: 6) {
                    Text(r.tag).font(.system(size: 8, weight: .semibold)).frame(width: 16, height: 16)
                        .background(tile, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Text(r.name).font(.system(size: 11)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                    Text(r.amount).font(.system(size: 11, weight: .medium)).monospacedDigit().lineLimit(1).fixedSize()
                }
                .frame(height: 20)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

/// The ↗ of 「开始」 (24-unit path M7 17 17 7 M9 7h8v8).
struct Arrow: Shape {
    func path(in r: CGRect) -> Path {
        let u = r.width / 24
        var p = Path()
        p.move(to: CGPoint(x: 7 * u, y: 17 * u)); p.addLine(to: CGPoint(x: 17 * u, y: 7 * u))
        p.move(to: CGPoint(x: 9 * u, y: 7 * u)); p.addLine(to: CGPoint(x: 17 * u, y: 7 * u)); p.addLine(to: CGPoint(x: 17 * u, y: 15 * u))
        return p
    }
}

struct Bar: View {
    let ratio: Double
    let height: CGFloat
    let radius: CGFloat
    let track: Color
    let fill: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: radius).fill(track)
                RoundedRectangle(cornerRadius: radius).fill(fill).frame(width: g.size.width * min(1, max(0, ratio)))
            }
        }
        .frame(height: height)
    }
}
