import SwiftUI
struct Theme {
    let background: Color, paper: Color, ink: Color, muted: Color, accent: Color, lime: Color, line: Color, soft: Color
    init(_ mood: Mood = .calm) { self.init(palette: mood.rawValue) }
    /// One of the 20 colour sets (the 一念 palettes from the backend, mock v5 §7): background, paper, ink, muted, accent, lime, line, soft.
    static let table: [String: [UInt32]] = [
        "calm": [0xf5f6f1,0xfffefa,0x34493e,0x606b5e,0x536b4c,0xe0e8ce,0xe4e7de,0xecefe5],   // 鼠尾草
        "bright": [0xfaf6ec,0xfffdf7,0x65502e,0x75674f,0xa6813b,0xf0e2b9,0xeee4ce,0xf3ebd8],   // 麦穗
        "energy": [0xfcf2ed,0xfffaf6,0x774636,0x806356,0xb46c4d,0xf4d8c8,0xefded3,0xf8e6dc],   // 陶土
        "low": [0xf0f4f8,0xfbfcff,0x3b526d,0x607086,0x637e9d,0xdce6f0,0xdee5ed,0xe7edf5],   // 雾蓝
        "quiet": [0xf5f2f8,0xfdfbff,0x57486b,0x72627f,0x87729f,0xe9dff2,0xe6deec,0xeee8f4],   // 薰衣草
        "mist": [0xf0f7f7,0xf7ffff,0x3d5c5a,0x5e7472,0x4f7f7c,0xd4eae9,0xdce9e9,0xe6f2f1],   // 雾青
        "moss": [0xf7f9ee,0xfefff7,0x5d6336,0x747959,0x77803f,0xebefcf,0xeaecd9,0xf2f5e3],   // 苔绿
        "pine": [0xeff8f4,0xf7fffb,0x3a5f4e,0x5b766a,0x3e6e58,0xd2ece0,0xdbebe4,0xe5f3ec],   // 松针
        "mint": [0xeff8f6,0xf7fffd,0x396057,0x5a7770,0x4e9282,0xd1eee7,0xdaebe7,0xe4f4f0],   // 薄荷
        "sky": [0xedf5fa,0xf7fcff,0x315268,0x556c7d,0x4f8db8,0xcbe3f3,0xd7e5ef,0xe1eef7],   // 天青
        "sea": [0xeef5f9,0xf7fcff,0x335366,0x566d7b,0x3a6a86,0xcce4f2,0xd8e6ee,0xe2eff6],   // 深海
        "indigo": [0xeff0f8,0xf7f8ff,0x3a3e5f,0x5b5e76,0x5c63a3,0xd2d4ec,0xdbddeb,0xe5e6f3],   // 靛蓝
        "plum": [0xf7f0f6,0xfff7fd,0x5d3c55,0x745d6f,0x86517a,0xebd3e6,0xeadce7,0xf2e6ef],   // 李子
        "rose": [0xf8eff2,0xfff7fa,0x603945,0x775b63,0xab6479,0xedd1d9,0xebdbe0,0xf4e4e9],   // 玫瑰
        "coral": [0xfaeeed,0xfff8f7,0x6a362f,0x7e5853,0xc26a5f,0xf4cfca,0xf0d9d6,0xf7e3e0],   // 珊瑚
        "apricot": [0xfcf4eb,0xfffbf7,0x704c29,0x82694f,0xc98a4b,0xf4dfca,0xf0e3d5,0xf9ecdf],   // 杏子
        "mustard": [0xfbf9ec,0xfffef7,0x6f662a,0x827b50,0xa39432,0xf4eeca,0xf0edd5,0xf9f5df],   // 芥末
        "tea": [0xf8f3ef,0xfffbf7,0x604a39,0x77675b,0x7c5c43,0xedddd1,0xebe2db,0xf4ebe4],   // 茶褐
        "sand": [0xf6f4f1,0xfffcf7,0x574e42,0x706961,0x8c7b66,0xe9e0d6,0xe7e3df,0xf0ece8],   // 沙丘
        "graphite": [0xf1f4f6,0xf7fbff,0x494c50,0x66696b,0x5f6469,0xd6dfe9,0xdfe3e7,0xe8ecf0],   // 石墨
    ]
    init(palette id: String) {
        let values = Self.table[id] ?? Self.table["calm"]!
        let c = values.map { Color(red: Double(($0>>16)&255)/255,green: Double(($0>>8)&255)/255,blue: Double($0&255)/255) }
        background=c[0];paper=c[1];ink=c[2];muted=c[3];accent=c[4];lime=c[5];line=c[6];soft=c[7]
    }
}
struct Card<Content: View>: View {
    let theme: Theme
    var fill: Color? = nil
    @ViewBuilder var content: Content
    var body: some View { VStack(alignment: .leading,spacing: 16) { content }.frame(maxWidth: .infinity,alignment: .leading).padding(21).background(fill ?? theme.paper,in: RoundedRectangle(cornerRadius: 20)) }
}

// MARK: Components from PRP_UI_Mock.html
enum PRPButtonKind { case primary, light, ghost, danger }
struct PRPButtonStyle: ButtonStyle {
    let theme: Theme
    var kind: PRPButtonKind = .primary
    var small = false
    var block = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let (bg, fg): (Color, Color) = switch kind {
        case .primary: (theme.accent, theme.paper)
        case .light: (theme.lime, theme.ink)
        case .ghost: (theme.soft, theme.ink)
        case .danger: (Color(red: 0.643, green: 0.333, blue: 0.227), .white)
        }
        configuration.label.font(.system(size: small ? 12 : 13, weight: kind == .primary || kind == .danger ? .semibold : .medium))
            .padding(.horizontal, small ? 12 : 16).padding(.vertical, small ? 8 : 11)
            .frame(maxWidth: block ? .infinity : nil, minHeight: small ? 36 : 44)
            .background(bg, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(fg)
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}
extension View {
    func prpButton(_ theme: Theme, _ kind: PRPButtonKind = .primary, small: Bool = false, block: Bool = false) -> some View { buttonStyle(PRPButtonStyle(theme: theme, kind: kind, small: small, block: block)) }
}
/// Mock "segmented": soft track, selected segment on paper.
struct Segmented<T: Hashable>: View {
    let theme: Theme
    let options: [(T, String)]
    @Binding var selection: T
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.0) { value, label in
                Button { selection = value } label: {
                    Text(label).font(.system(size: 12)).frame(maxWidth: .infinity, minHeight: 36)
                        .background(selection == value ? theme.paper : .clear, in: RoundedRectangle(cornerRadius: 9))
                        .foregroundStyle(selection == value ? theme.ink : theme.muted)
                }.accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }.padding(4).background(theme.soft, in: RoundedRectangle(cornerRadius: 12))
    }
}
struct KindTag: View {
    let text: String
    let color: Color
    var body: some View { Text(text).font(.system(size: 10, weight: .medium)).tracking(1.4).foregroundStyle(color) }
}
/// Centred modal window over a dimmed backdrop (the mock's <dialog>). Not dismissed by tapping outside.
struct DimDialog<Content: View>: View {
    let theme: Theme
    /// Dialogs with text fields always scroll: switching layout when the keyboard appears would recreate the fields.
    var alwaysScroll = false
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            Color(red: 0.075, green: 0.17, blue: 0.137).opacity(0.33).ignoresSafeArea().contentShape(Rectangle()).onTapGesture {}.accessibilityHidden(true)
            // Short dialogs hug their content; tall ones (e.g. an exercise with variants) scroll inside the screen.
            Group {
                if alwaysScroll {
                    ScrollView { VStack(alignment: .leading, spacing: 14) { content }.padding(26) }.scrollDismissesKeyboard(.interactively)
                } else {
                    ViewThatFits(in: .vertical) {
                        VStack(alignment: .leading, spacing: 14) { content }.padding(26)
                        ScrollView { VStack(alignment: .leading, spacing: 14) { content }.padding(26) }
                    }
                }
            }
                .frame(maxWidth: 420)
                .background(theme.paper, in: RoundedRectangle(cornerRadius: 20))
                .shadow(color: .black.opacity(0.2), radius: 40, y: 20).padding(.horizontal, 20).padding(.vertical, 40)
                .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        }.foregroundStyle(theme.ink).tint(theme.accent).transition(.opacity)
    }
}
func shortDate(_ d: LocalDate) -> String { String(d.rawValue.suffix(5)).replacingOccurrences(of: "-", with: "/") }

/// The PRP mark from the mock: green rounded square, lime diamond outline, paper centre diamond.
struct AppIcon: View {
    var size: CGFloat = 26
    var body: some View {
        let u = size / 1024
        ZStack {
            RoundedRectangle(cornerRadius: 228 * u, style: .continuous).fill(Color(red: 0x53/255, green: 0x6b/255, blue: 0x4c/255))
            Diamond(inset: 200 * u).stroke(Color(red: 0xe0/255, green: 0xe8/255, blue: 0xce/255), style: StrokeStyle(lineWidth: 80 * u, lineJoin: .round))
            Diamond(inset: 384 * u).fill(Color(red: 0xff/255, green: 0xfe/255, blue: 0xfa/255))
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
    struct Diamond: Shape {
        let inset: CGFloat
        func path(in r: CGRect) -> Path { var p = Path(); p.move(to: CGPoint(x: r.midX, y: inset)); p.addLine(to: CGPoint(x: r.maxX - inset, y: r.midY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY - inset)); p.addLine(to: CGPoint(x: inset, y: r.midY)); p.closeSubpath(); return p }
    }
}
