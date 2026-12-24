import SwiftUI
import FinanceModel
import FinanceDomain
import HealthDomain

/// 记一笔: slides up to ~70% of the screen and never scrolls (Spec「记一笔面板」). The keypad takes the room left over.
/// Rules are in `Recording`; this view only shows the draft and forwards taps to the controller.
struct RecordOverlay: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var body: some View {
        ZStack(alignment: .bottom) {
            if model.recordOpen {
                Color(red: 0.075, green: 0.17, blue: 0.137).opacity(0.33).ignoresSafeArea()
                    .onTapGesture { model.closeRecord() }.accessibilityHidden(true).transition(.opacity)
                RecordSheet(model: model).transition(.move(edge: .bottom))
            }
        }.animation(.easeOut(duration: 0.2), value: model.recordOpen)
    }
}

struct RecordSheet: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    @FocusState private var noteFocused: Bool
    @State private var compact = false
    var t: Theme { app.theme }

    /// UI tests: size the panel as if the screen were this tall (acceptance at 390 × 740).
    static let testScreenHeight: CGFloat? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "--ui-sheet-screen"), a.count > i + 1, let v = Double(a[i + 1]) else { return nil }
        return CGFloat(v)
    }()

    var body: some View {
        GeometryReader { g in
            let screen = Self.testScreenHeight ?? (g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                VStack(spacing: 0) {
                    Button { model.closeRecord() } label: {
                        Capsule().fill(t.line).frame(width: 40, height: 5).frame(maxWidth: .infinity, minHeight: compact ? 16 : 22)
                    }.buttonStyle(.plain).accessibilityLabel("收起").accessibilityIdentifier("rec.handle")
                    if let x = model.record { panel(x) } else { empty }
                }
                .padding(.horizontal, 18).padding(.bottom, noteFocused ? 10 : max(g.safeAreaInsets.bottom, 14))
                .frame(maxWidth: 560)
                // Fixed height while the keypad shows; with the system keyboard up (note) it hugs its content.
                .frame(height: noteFocused ? nil : (screen * 0.7).rounded(), alignment: .top)
                .background(t.background, in: TopRounded(radius: 24))
                .accessibilityElement(children: .contain).accessibilityIdentifier("rec.sheet")
            }
            .frame(maxWidth: .infinity)
            .ignoresSafeArea(.container, edges: .bottom)
            .onAppear { compact = screen < 800 }
            .onChange(of: screen) { compact = $0 < 800 }
        }
        .foregroundStyle(t.ink).tint(t.accent)
    }

    // MARK: no account yet

    var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("记一笔").font(.system(size: 17, weight: .semibold)); Spacer(); Button("取消") { model.closeRecord() }.font(.system(size: 13)) }
            Card(theme: t) {
                Text("还没有账户").font(.system(size: 16, weight: .semibold))
                SubText("先添加一个账户再记账。")
                Button("＋ 添加账户") { model.pickNewAccount = true; model.dialog = .accountForm(nil) }
                    .prpButton(t, .light).accessibilityIdentifier("rec.addAccount")
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: the panel

    @ViewBuilder func panel(_ x: EntryDraft) -> some View {
        let acc = model.state.account(x.accountId)
        Segmented(theme: t, options: [(CategoryDirection.expense, "支出"), (.income, "收入")],
                  selection: Binding(get: { x.direction }, set: { d in model.editRecord { Recording.setDirection(d, $0, state: model.state) } }))
            .padding(.bottom, compact ? 5 : 8)
        categories(x).padding(.bottom, compact ? 3 : 6)
        amountCard(x, account: acc)
        subLine(x, account: acc).padding(.horizontal, 4).padding(.vertical, compact ? 2 : 4)
        itemsRow(x).padding(.bottom, compact ? 4 : 6)
        HStack(spacing: 6) {
            TextField("备注", text: Binding(get: { x.note }, set: { n in model.editRecord { Recording.setNote(String(n.prefix(60)), $0) } }))
                .font(.system(size: 13)).padding(.horizontal, 12).frame(minHeight: compact ? 32 : 36)
                .background(t.paper, in: RoundedRectangle(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).stroke(t.line))
                .focused($noteFocused).submitLabel(.done).accessibilityLabel("备注").accessibilityIdentifier("rec.note")
            ChipButton(label: Recording.dateLabel(x.date, today: model.today).replacingOccurrences(of: " · ", with: " "), selected: false) {
                noteFocused = false; model.dialog = .datePicker
            }.accessibilityIdentifier("rec.date")
        }.padding(.bottom, compact ? 4 : 6)
        if let acc {
            Button { noteFocused = false; model.dialog = .accountPicker } label: {
                Text("\(AccountRules.typeIcon(acc.accountType)) \(acc.institution) · \(acc.currency) ▾")
                    .font(.system(size: 12)).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, minHeight: compact ? 30 : 34)
                    .background(t.accent, in: Capsule()).foregroundStyle(t.paper)
            }.buttonStyle(.plain).accessibilityIdentifier("rec.account").padding(.bottom, compact ? 5 : 8)
        }
        if !noteFocused { keypad }
    }

    func categories(_ x: EntryDraft) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(CategoryRules.active(x.direction, state: model.state)) { c in
                    let on = c.id == x.categoryId
                    Button { model.editRecord { Recording.setCategory(c.id, $0) } } label: {
                        VStack(spacing: 2) {
                            Text(c.icon).font(.system(size: 19)).frame(width: 38, height: 32)
                                .background(on ? t.lime : t.paper, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? t.accent : t.line))
                            Text(c.name).font(.system(size: 10)).lineLimit(1).foregroundStyle(on ? t.ink : t.muted)
                        }.frame(width: 52)
                    }.buttonStyle(.plain).accessibilityLabel(c.name).accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("rec.cat.\(c.name)")
                }
            }.padding(.horizontal, 2).padding(.vertical, 1)
        }
    }

    func amountCard(_ x: EntryDraft, account: Account?) -> some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(CurrencyRules.choices(state: model.state)) { c in
                        let on = c.code == x.currency
                        Button(c.code) { model.switchRecordCurrency(c.code) }
                            .font(.system(size: 10)).padding(.horizontal, 7).frame(minHeight: 26)
                            .background(on ? t.ink : .clear, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(on ? t.ink : t.line))
                            .foregroundStyle(on ? t.paper : t.muted).buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("rec.cur.\(c.code)")
                    }
                }
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button { model.setActualMode(false) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(model.state.currency(x.currency)?.symbol.trimmingCharacters(in: .whitespaces) ?? x.currency).font(.system(size: 14)).foregroundStyle(t.muted)
                    Text(x.amountText).font(.system(size: 30, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityIdentifier("rec.amount")
                }.opacity(model.actualMode ? 0.45 : 1)
            }.buttonStyle(.plain).layoutPriority(1)
        }
        .padding(.horizontal, 12).frame(minHeight: compact ? 44 : 50)
        .background(t.paper, in: RoundedRectangle(cornerRadius: 14))
    }

    /// Left: how it reaches the account (tap 「实际扣款」 to type what the bank really took). Right: the items total.
    @ViewBuilder func subLine(_ x: EntryDraft, account: Account?) -> some View {
        let note = Recording.itemsNote(x, state: model.state)
        HStack(spacing: 6) {
            Text(Recording.conversionText(x, state: model.state)).font(.system(size: 10)).foregroundStyle(t.muted)
                .lineLimit(1).minimumScaleFactor(0.75).accessibilityIdentifier("rec.conv")
            if let account, account.currency != x.currency {
                let sym = model.state.currency(account.currency)?.symbol.trimmingCharacters(in: .whitespaces) ?? ""
                Button(model.actualMode ? "实际 \(sym)\(model.actualText)" : (x.actualAccountAmount == nil ? "实际扣款" : "改")) {
                    model.setActualMode(!model.actualMode)
                }
                .font(.system(size: 10, weight: .medium)).padding(.horizontal, 8).frame(minHeight: 22)
                .background(model.actualMode ? t.accent : t.lime, in: Capsule()).foregroundStyle(model.actualMode ? t.paper : t.ink)
                .buttonStyle(.plain).fixedSize().accessibilityIdentifier("rec.actual")
            }
            Spacer(minLength: 0)
            if let note {
                Text(note.text).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(note.warn ? HealthColors.warn : t.muted).accessibilityIdentifier("rec.items.note")
            }
        }.frame(minHeight: 22)
    }

    func itemsRow(_ x: EntryDraft) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(x.lines.enumerated()), id: \.offset) { i, l in
                    let it = model.state.item(l.itemId)
                    HStack(spacing: 4) {
                        if let a = it?.area { Image(systemName: areaSymbol(a, model.state)).font(.system(size: 10)) }
                        Text(lineLabel(l, it, x)).font(.system(size: 11)).lineLimit(1)
                        Button { model.editRecord { Recording.removeLine(at: i, $0) } } label: { Text("×").frame(width: 22, height: 22) }
                            .buttonStyle(.plain).accessibilityLabel("删除")
                    }.padding(.leading, 8).padding(.trailing, 2).frame(minHeight: 28)
                        .background(t.paper, in: Capsule()).overlay(Capsule().stroke(t.line))
                }
                Button(x.lines.isEmpty ? "＋ 物品（选填）" : "＋ 物品") { noteFocused = false; model.openItemPicker() }
                    .font(.system(size: 11)).padding(.horizontal, 12).frame(minHeight: 28)
                    .background(t.lime, in: Capsule()).foregroundStyle(t.accent).buttonStyle(.plain).accessibilityIdentifier("rec.items.add")
                if Recording.areas(x.lines, state: model.state).count > 1 { SubText("跨区域", size: 10) }
            }
        }
    }

    func lineLabel(_ l: EntryLine, _ it: StockItem?, _ x: EntryDraft) -> String {
        var s = it?.name ?? "?"
        if let it, it.kind == .qty, let q = l.qty { s += " " + Restock.amountText(q, unit: it.unit) }
        if let spec = l.spec { s += " · " + spec }
        if let a = l.amount { s += " · " + model.money(a, x.currency) }
        return s
    }

    var keypad: some View {
        let rows = stride(from: 0, to: 16, by: 4).map { Array(Recording.keys[$0..<$0 + 4]) }
        return VStack(spacing: 6) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { k in
                        Button { model.recordKey(k) } label: {
                            Text(k).font(.system(size: ["取消", "再记", "完成"].contains(k) ? 15 : 20, weight: k == "完成" ? .semibold : .regular))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(keyFill(k), in: RoundedRectangle(cornerRadius: 13))
                                .overlay(RoundedRectangle(cornerRadius: 13).stroke(k == "完成" ? .clear : t.line))
                                .foregroundStyle(k == "完成" ? t.paper : (k == "取消" ? t.muted : t.ink))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("rec.key.\(k)")
                    }
                }.frame(minHeight: compact ? 32 : 36, maxHeight: 54)
            }
        }.frame(maxHeight: .infinity)
    }

    func keyFill(_ k: String) -> Color {
        if k == "完成" { return t.accent }
        return ["⌫", "C", "再记"].contains(k) ? t.soft : t.paper
    }
}

/// A rectangle with rounded top corners (iOS 16 has no UnevenRoundedRectangle).
struct TopRounded: Shape {
    var radius: CGFloat
    func path(in r: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: r, byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}

// MARK: dialogs over the panel

struct AccountPickerDialog: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    var body: some View {
        DimDialog(theme: app.theme, alwaysScroll: true) {
            HStack {
                Text("选择账户").font(.system(size: 20, weight: .semibold)); Spacer()
                Button("管理账户 ›") {
                    model.dialog = nil; model.closeRecord(); model.accountsTab = .accounts; app.selectTab("fin.accounts")
                }.font(.system(size: 13))
            }
            ForEach(AccountRules.cards(state: model.state)) { card in
                SubText("\(AccountRules.typeIcon(card.type)) \(card.institution)\(card.name.map { " · \($0)" } ?? "")", size: 11)
                ForEach(card.accounts) { a in
                    let on = a.id == model.record?.accountId
                    ListRowButton(action: { model.pickRecordAccount(a.id) }) {
                        Text(CurrencyRules.flag(a.currency))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(a.currency) · \(model.state.currency(a.currency)?.name ?? a.currency)账户").font(.system(size: 14, weight: .semibold))
                            SubText("余额 \(model.money(card.balances[a.id] ?? 0, a.currency))", size: 11)
                        }
                        Spacer()
                        if on { Text("✓") }
                    }.accessibilityIdentifier("pick.\(a.id)")
                }
            }
            Button("＋ 新增账户") { model.pickNewAccount = true; model.dialog = .accountForm(nil) }
                .prpButton(app.theme, .light, block: true).accessibilityIdentifier("pick.new")
            Button("取消") { model.dialog = nil }.prpButton(app.theme, .ghost, block: true)
        }
    }
}

struct RecordDateDialog: View {
    @ObservedObject var model: FinanceController
    @EnvironmentObject var app: AppModel
    @State private var other = Date()
    var body: some View {
        let today = model.today
        DimDialog(theme: app.theme) {
            DialogHeader(title: "选择日期", close: "取消") { model.dialog = nil }
            HStack(spacing: 6) {
                ForEach([(today, "今天"), (HealthDate.adding(-1, to: today), "昨天"), (HealthDate.adding(-2, to: today), "前天")], id: \.0) { d, l in
                    ChipButton(label: l, selected: model.record?.date == d) { pick(d) }.accessibilityIdentifier("date.\(l)")
                }
            }
            HStack {
                SubText("其他日期", size: 11); Spacer()
                DatePicker("其他日期", selection: $other, in: ...HistoryFilterView.date(today), displayedComponents: .date).labelsHidden()
            }
            Button("确定") { pick(HealthDate.today(other)) }.prpButton(app.theme, block: true).accessibilityIdentifier("date.ok")
        }
        .onAppear { if let d = model.record?.date { other = HistoryFilterView.date(d) } }
    }
    func pick(_ d: String) {
        let v = min(d, model.today)
        model.editRecord { var x = $0; x.date = v; return x }
        model.dialog = nil
    }
}

struct OverBudgetDialog: View {
    @ObservedObject var model: FinanceController
    let info: OverBudget
    @EnvironmentObject var app: AppModel
    var body: some View {
        DimDialog(theme: app.theme) {
            Text(info.title).font(.system(size: 20, weight: .semibold))
            SubText(info.intro)
            VStack(spacing: 0) {
                ForEach(info.rows, id: \.label) { r in
                    HStack(alignment: .firstTextBaseline) {
                        Text(r.label).font(.system(size: 12)).foregroundStyle(app.theme.muted)
                        Spacer(minLength: 10)
                        Text(r.detail).font(.system(size: 13)).foregroundStyle(HealthColors.warn)
                    }.padding(.vertical, 7).overlay(alignment: .bottom) { app.theme.line.frame(height: 1) }
                }
            }.accessibilityIdentifier("over.rows")
            if let n = info.note { SubText(n, size: 11) }
            HStack {
                Button("调整预算") { model.dialog = .budget }.font(.system(size: 13)).accessibilityIdentifier("over.budget")
                Spacer()
                Button("知道了") { model.dialog = nil }.prpButton(app.theme).accessibilityIdentifier("over.ok")
            }
        }
    }
}

struct NoticeDialog: View {
    @ObservedObject var model: FinanceController
    let title: String
    let message: String
    @EnvironmentObject var app: AppModel
    var body: some View {
        DimDialog(theme: app.theme) {
            Text(title).font(.system(size: 20, weight: .semibold))
            SubText(message, size: 13)
            HStack { Spacer(); Button("知道了") { model.dialog = nil }.prpButton(app.theme) }
        }
    }
}
