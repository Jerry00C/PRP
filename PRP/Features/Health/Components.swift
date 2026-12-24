import SwiftUI
import UIKit
import HealthModel
import HealthDomain

/// Colors used only for "skipped" and warnings in the mock (`.skip-tag`, `.warn`).
enum HealthColors {
    static let skipBG = Color(red: 0xf9 / 255, green: 0xec / 255, blue: 0xe7 / 255)
    static let skipFG = Color(red: 0xa5 / 255, green: 0x58 / 255, blue: 0x3a / 255)
    static let warn = Color(red: 0xb0 / 255, green: 0x64 / 255, blue: 0x3f / 255)
    static let carbBG = Color(red: 0xf3 / 255, green: 0xeb / 255, blue: 0xd8 / 255), carbFG = Color(red: 0x6f / 255, green: 0x5a / 255, blue: 0x32 / 255)
    static let fatBG = Color(red: 0xf8 / 255, green: 0xe3 / 255, blue: 0xd6 / 255), fatFG = Color(red: 0x8a / 255, green: 0x4f / 255, blue: 0x37 / 255)
    static let carbBar = Color(red: 0xc9 / 255, green: 0xa3 / 255, blue: 0x5a / 255), fatBar = Color(red: 0xb6 / 255, green: 0x88 / 255, blue: 0x6f / 255)
}

struct PageTitle<Trailing: View>: View {
    let text: String
    @ViewBuilder var trailing: Trailing
    var body: some View { HStack { Text(text).font(.system(size: 28, weight: .semibold)).tracking(-1); Spacer(); trailing } }
}
extension PageTitle where Trailing == EmptyView { init(_ text: String) { self.text = text; trailing = EmptyView() } }
extension PageTitle { init(_ text: String, @ViewBuilder trailing: () -> Trailing) { self.text = text; self.trailing = trailing() } }

struct SubText: View {
    let text: String
    var size: CGFloat = 12
    var color: Color? = nil
    @EnvironmentObject var app: AppModel
    init(_ text: String, size: CGFloat = 12, color: Color? = nil) { self.text = text; self.size = size; self.color = color }
    var body: some View { Text(text).font(.system(size: size)).foregroundStyle(color ?? app.theme.muted) }
}

struct ChipButton: View {
    let label: String
    let selected: Bool
    var small = false
    let action: () -> Void
    @EnvironmentObject var app: AppModel
    var body: some View {
        Button(action: action) {
            Text(label).font(.system(size: small ? 11 : 12)).lineLimit(1).padding(.horizontal, small ? 11 : 13).frame(minHeight: small ? 30 : 36)
                .background(selected ? app.theme.accent : app.theme.soft, in: Capsule()).foregroundStyle(selected ? app.theme.paper : app.theme.ink)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// `.wk-status` pill.
struct StatusPill: View {
    enum Style { case planned, done, progress, skipped }
    let text: String
    let style: Style
    @EnvironmentObject var app: AppModel
    var body: some View {
        let (bg, fg): (Color, Color) = switch style {
        case .planned: (app.theme.soft, app.theme.muted)
        case .done: (app.theme.accent, app.theme.paper)
        case .progress: (app.theme.lime, app.theme.accent)
        case .skipped: (HealthColors.skipBG, HealthColors.skipFG)
        }
        Text(text).font(.system(size: 11)).padding(.horizontal, 10).padding(.vertical, 4).background(bg, in: Capsule()).foregroundStyle(fg).lineLimit(1).fixedSize()
    }
}

struct MacroGrid: View {
    let macro: Macro
    var dark = false
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack(alignment: .top, spacing: 15) {
            ForEach([("Protein", macro.protein), ("Carbs", macro.carb), ("Fat", macro.fat)], id: \.0) { name, v in
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 10)).foregroundStyle(dark ? app.theme.lime : app.theme.muted)
                    Text("\(Int(v.rounded())) g").font(.system(size: 19, weight: .medium))
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// ← | range or 回到今天 | →
struct WeekNav: View {
    let start: String
    let showsRange: Bool
    let prev: () -> Void, next: () -> Void, toToday: () -> Void
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack {
            Button("←", action: prev).frame(minWidth: 44, minHeight: 36).accessibilityLabel("前一周")
            Spacer()
            if showsRange { SubText("\(HealthDate.short(start)) — \(HealthDate.short(HealthDate.adding(6, to: start)))") }
            else { Button("回到今天", action: toToday).font(.system(size: 13)).accessibilityIdentifier("week.today") }
            Spacer()
            Button("→", action: next).frame(minWidth: 44, minHeight: 36).accessibilityLabel("后一周")
        }.foregroundStyle(app.theme.accent)
    }
}

/// One day of the week strip (mock `.date-cell`). Days outside the display range are grey and not tappable.
struct DayCellView: View {
    let cell: DayCell
    let action: () -> Void
    @EnvironmentObject var app: AppModel
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(cell.weekday).font(.system(size: 10))
                Text(cell.day).font(.system(size: 23, weight: .medium))
                Text(cell.label).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.6)
                if let p = cell.progress { Text(p).font(.system(size: 9)).opacity(0.6) }
            }.frame(maxWidth: .infinity, minHeight: 96).padding(.vertical, 8)
                .background(cell.selected ? app.theme.accent : app.theme.soft, in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(cell.complete && !cell.selected ? app.theme.accent : .clear, lineWidth: 1))
                .foregroundStyle(cell.selected ? app.theme.paper : app.theme.muted)
                .opacity(cell.enabled ? 1 : 0.35)
        }.buttonStyle(.plain).disabled(!cell.enabled)
            .accessibilityIdentifier("date.\(cell.date)").accessibilityAddTraits(cell.selected ? .isSelected : [])
    }
}

struct DetailRow: View {
    let left: String
    let right: String
    var bold = false
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(left).font(.system(size: 12, weight: bold ? .semibold : .regular)).foregroundStyle(bold ? app.theme.ink : app.theme.muted)
            Spacer(minLength: 10)
            Text(right).font(.system(size: 13, weight: bold ? .semibold : .regular)).multilineTextAlignment(.trailing)
        }.padding(.vertical, 7).overlay(alignment: .bottom) { app.theme.line.frame(height: 1) }
    }
}

struct RoundHeader: View {
    let text: String
    @EnvironmentObject var app: AppModel
    var body: some View { Text(text).font(.system(size: 11, weight: .semibold)).tracking(1).foregroundStyle(app.theme.muted).padding(.top, 12) }
}

/// Labelled text input used in dialogs (mock `label` + `input`).
struct FieldBox: View {
    let label: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var placeholder = ""
    var disabled = false
    var id: String? = nil
    @EnvironmentObject var app: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 11)).foregroundStyle(app.theme.muted)
            TextField(placeholder, text: $text).keyboardType(keyboard).disabled(disabled).font(.system(size: 14))
                .padding(.horizontal, 10).frame(minHeight: 40).background(app.theme.paper, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(app.theme.line)).opacity(disabled ? 0.6 : 1)
                .accessibilityLabel(label).accessibilityIdentifier(id ?? "field.\(label)")
        }
    }
}

struct ToastView: View {
    let text: String
    @EnvironmentObject var app: AppModel
    var body: some View {
        Text(text).font(.system(size: 12)).multilineTextAlignment(.center).padding(.horizontal, 22).padding(.vertical, 13)
            .background(app.theme.ink, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(app.theme.paper)
            .shadow(color: .black.opacity(0.13), radius: 15, y: 5).padding(.horizontal, 24).accessibilityIdentifier("toast")
    }
}

/// Two-tap confirm for small destructive links (mock `data-sure`).
struct ConfirmLink: View {
    let label: String
    let confirm: String
    let action: () -> Void
    @State private var armed = false
    var body: some View {
        Button(armed ? confirm : label) { if armed { action(); armed = false } else { armed = true } }
            .font(.system(size: 12)).foregroundStyle(HealthColors.warn)
    }
}

/// `.dinner-tools` style row of dialog buttons.
struct DialogFooter<Leading: View>: View {
    @ViewBuilder var leading: Leading
    let cancel: String
    let confirm: String?
    let onCancel: () -> Void
    var onConfirm: () -> Void = {}
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack(spacing: 10) {
            leading; Spacer()
            Button(cancel, action: onCancel).prpButton(app.theme, .ghost)
            if let confirm { Button(confirm, action: onConfirm).prpButton(app.theme).accessibilityIdentifier("dialog.confirm") }
        }.padding(.top, 8)
    }
}

func decimal(_ s: String) -> Double? { Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "，", with: ".").replacingOccurrences(of: ",", with: ".")) }

/// Mock `.chip-row`: items keep their own width, left-aligned, wrapping to the next line (flex-wrap).
struct WrapLayout: Layout {
    var spacing: CGFloat = 7
    var lineSpacing: CGFloat = 7

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(ProposedViewSize(width: maxW, height: nil))
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + lineSpacing; rowH = 0 }
            width = max(width, x + s.width)
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return CGSize(width: maxW.isFinite ? maxW : width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > 0 && x + s.width > bounds.width { x = 0; y += rowH + lineSpacing; rowH = 0 }
            v.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(width: s.width, height: s.height))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}
