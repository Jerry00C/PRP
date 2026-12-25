import SwiftUI
import HealthDomain
@main
struct PRPApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model)
                .task { await model.bootstrap(); model.applyPendingLink(); KeyboardDismiss.install() }
                .onOpenURL { model.open($0) }                      // widget deep links (prp://…)
        }
    }
}
struct RootView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ZStack {
            model.theme.background.ignoresSafeArea()
            if !model.ready {
                VStack(spacing: 24) {
                    Text("PRP").font(.largeTitle).tracking(9).accessibilityIdentifier("prp.wordmark")
                    if let error = model.error {
                        Text(error); Text("Your data has not been reset.").font(.footnote)
                        Button("Retry") { Task { await model.bootstrap() } }
                    } else { ProgressView() }
                }.padding()
            } else if let account = model.account { AuthGate(account: account) }
            else { ShellView() }
        }.foregroundStyle(model.theme.ink).tint(model.theme.accent)
    }
}
/// 账号 first (mock v8), then the App; there is no PIN (2026-12-18). Observes the account so signing in / out switches pages.
struct AuthGate: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var account: AccountController
    var body: some View {
        Group {
            if account.showsAuth { AuthView(account: account) }
            else { ShellView().onAppear { model.applyPendingLink() } }
        }
        // Health and 一念 are the signed-in account's, loaded from the cloud (2026-12-18).
        .task(id: account.session?.userId) { await model.openUser(account.session?.userId) }
    }
}
struct ShellView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if let health = model.health, let finance = model.finance, let mind = model.mind, let proposals = model.proposals {
            HealthShell(health: health, finance: finance, mind: mind, proposals: proposals)
        }
        else { CloudLoadingView() }
    }
}
/// While Health and 一念 load; when that fails, why, with 重试 and 退出登录.
struct CloudLoadingView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 18) {
            Text("PRP").font(.largeTitle).tracking(9).accessibilityIdentifier("prp.wordmark")
            if let e = model.dataError {
                Text(e).multilineTextAlignment(.center).accessibilityIdentifier("cloud.error")
                Button("重试") { Task { await model.openUser(model.account?.session?.userId, force: true) } }
                    .prpButton(model.theme).accessibilityIdentifier("cloud.retry")
                Button("退出登录") { Task { await model.account?.signOut() } }.font(.footnote).foregroundStyle(model.theme.muted)
            } else {
                ProgressView(); Text("正在读取数据…").font(.footnote).foregroundStyle(model.theme.muted)
            }
        }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
/// The unlocked app: Home and the Health area (Train · Diet · Mine) plus the Import page.
struct HealthShell: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var health: HealthController
    @ObservedObject var finance: FinanceController
    @ObservedObject var mind: MindController
    @ObservedObject var proposals: ProposalsController
    @Environment(\.scenePhase) private var phase
    var body: some View {
        let t = model.theme
        VStack(spacing: 0) {
            HStack {
                if FinanceRoute.walletTabs.contains(model.tab) || model.tab == FinanceRoute.stock {
                    HStack(spacing: 10) {
                        Button("‹ Home") { model.selectTab("Home") }.font(.system(size: 12)).foregroundStyle(t.accent).frame(minHeight: 44).accessibilityIdentifier("nav.home")
                        Button(model.tab == FinanceRoute.stock ? "FINANCE · 家当" : "FINANCE · 钱袋") { if model.tab != FinanceRoute.stock { model.selectTab("fin.home") } }
                            .font(.system(size: 12, weight: .semibold)).tracking(2).foregroundStyle(t.ink).accessibilityIdentifier("prp.wordmark")
                    }
                } else if model.tab == "Mind" {
                    HStack(spacing: 10) {
                        Button("‹ Home") { model.selectTab("Home") }.font(.system(size: 12)).foregroundStyle(t.accent).frame(minHeight: 44).accessibilityIdentifier("nav.home")
                        Text("一念").font(.system(size: 12, weight: .semibold)).tracking(2).accessibilityIdentifier("prp.wordmark")
                    }
                } else if healthTabs.contains(model.tab) {
                    HStack(spacing: 10) {
                        Button("‹ Home") { model.selectTab("Home") }.font(.system(size: 12)).foregroundStyle(t.accent).frame(minHeight: 44).accessibilityIdentifier("nav.home")
                        Text("HEALTH").font(.system(size: 12, weight: .semibold)).tracking(2).accessibilityIdentifier("prp.wordmark")
                    }
                } else {
                    Button { if model.tab != "Home" { model.closeImport(); model.closeExport() } } label: { HStack(spacing: 9) { AppIcon(size: 26); Text("PRP").font(.system(size: 22, weight: .semibold)).tracking(3) } }.foregroundStyle(t.ink).accessibilityIdentifier("prp.wordmark")
                }
                Spacer()
            }.padding(.horizontal, 24).padding(.top, 12)
            if healthTabs.contains(model.tab) {
                // Train / Diet / Mine: one TabView page each, each with its own scroll view that stays alive,
                // so every tab keeps its own scroll position. The system tab bar is hidden (custom bar below).
                TabView(selection: Binding(get: { model.tab }, set: { model.selectTab($0) })) {
                    TabPage { TrainView(model: health) }.tag("Train").toolbar(.hidden, for: .tabBar)
                    DietView(model: health).tag("Diet").toolbar(.hidden, for: .tabBar)      // sub-tabs scroll on their own
                    MineView(model: health).tag("Mine").toolbar(.hidden, for: .tabBar)
                }
            } else if FinanceRoute.walletTabs.contains(model.tab) {
                // 钱袋: 首页 / 统计 / 账单 / 账户, each its own scroll view (the ＋ in the middle is not a page).
                TabView(selection: Binding(get: { model.tab }, set: { model.selectTab($0) })) {
                    TabPage { WalletHomePage(model: finance) }.tag("fin.home").toolbar(.hidden, for: .tabBar)
                    TabPage { StatsPage(model: finance) }.tag("fin.stats").toolbar(.hidden, for: .tabBar)
                    TabPage { BillsPage(model: finance) }.tag("fin.bills").toolbar(.hidden, for: .tabBar)
                    TabPage { AccountsPage(model: finance) }.tag("fin.accounts").toolbar(.hidden, for: .tabBar)
                }
            } else {
                switch model.tab {
                case FinanceRoute.stock: TabPage { StockRoot(model: finance) }.id(finance.stockScreen)      // each page starts at the top
                case "Mind": TabPage { MindPage(model: mind) }
                case "Import": TabPage { ImportPage(model: health) }
                case "Export": TabPage { ExportPage(model: health) }
                case FinanceRoute.export: TabPage { FinanceExportPage(model: finance) }
                default: TabPage { HomeView(health: health, finance: finance, mind: mind, proposals: proposals) }
                }
            }
            if FinanceRoute.walletTabs.contains(model.tab) { WalletNav(model: finance) }
            if healthTabs.contains(model.tab) {
                HStack {
                    ForEach(Array(zip(healthTabs, ["arrow.up.right", "circle.lefthalf.filled", "diamond"])), id: \.0) { name, icon in
                        Button { model.selectTab(name) } label: {
                            VStack(spacing: 5) { Image(systemName: icon).font(.title3); Text(name).font(.caption) }.frame(maxWidth: .infinity, minHeight: 50).background(model.tab == name ? t.lime : .clear, in: RoundedRectangle(cornerRadius: 13))
                        }.foregroundStyle(model.tab == name ? t.ink : t.muted).accessibilityIdentifier("tab.\(name)")
                    }
                }.padding(.horizontal, 15).padding(.vertical, 8).overlay(alignment: .top) { t.line.frame(height: 1) }
            }
        }
        .background(t.background.ignoresSafeArea())      // the TabView / NavigationStack hosts would otherwise show system white
        .overlay { if health.mealEditor != nil { MealEditorDialog(model: health) } }
        .overlay { if health.clearAllAsk { ClearHealthDialog(model: health) } }                 // Home 🗑 Clear
        .overlay { if health.dayPlan != nil { DayPlanPage(model: health) } }          // 编辑整天 (under the day-goal dialog)
        .overlay { if let date = health.clearDayAsk { ClearDayDialog(model: health, date: date) } }
        .overlay { if health.mealTypesOpen { MealTypesPage(model: health) } }        // 餐次 ⚙
        .overlay { if health.recordEditor != nil { RecordEditorPage(model: health) } }          // 编辑记录
        .overlay { if let d = health.yogaRecord { YogaRecordDialog(model: health, draft: d) } }   // 瑜伽「记录」
        .overlay { if health.sessionEditor != nil { SessionEditorPage(model: health) } }   // 编辑训练
        .overlay { if let d = health.newSessionDate { NewSessionDialog(model: health, date: d) } }
        .overlay { if health.pickerOpen { ExercisePickerDialog(model: health) } }
        .overlay { if let d = health.mineDialog { MineDialogHost(model: health, dialog: d) } }
        .overlay { if let a = health.adjustTarget { PlanAdjustDialog(model: health, target: a).id(a) } }    // above 动作库 dialogs
        .overlay { if health.supersetFormOpen { SupersetDialog(model: health) } }
        .overlay { RecordOverlay(model: finance) }
        .overlay { if let d = finance.dialog { FinanceDialogHost(model: finance, dialog: d) } }
        .keyboardDoneBar()
        // With 记一笔 open the toast sits at the top so it does not cover the keypad.
        .overlay(alignment: finance.recordOpen ? .top : .bottom) {
            if let toast = health.toast ?? finance.toast ?? mind.toast {
                ToastView(text: toast).padding(.bottom, 90).padding(.top, finance.recordOpen ? 56 : 0).allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.18), value: health.toast)
        // 一念 (mock v5): the sheet after a tap on a Home mood; 「添加心情」 / a record; 「心情 ⚙」
        .sheet(isPresented: Binding(get: { mind.quick != nil }, set: { if !$0 { mind.finishQuick() } })) {
            QuickMoodSheet(model: mind).environmentObject(model).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: Binding(get: { mind.editor != nil }, set: { if !$0 { mind.editor = nil } })) {
            if let d = mind.editor { EntryEditorSheet(model: mind, draft: d).environmentObject(model).presentationDetents([.large]) }
        }
        .fullScreenCover(isPresented: $proposals.open) { ProposalsPage(model: proposals).environmentObject(model) }   // 待确认
        .fullScreenCover(isPresented: $mind.moodsOpen) { MoodsPage(model: mind).environmentObject(model) }
        // mock v7 §6: 保存一餐 / 一天 / 一周; 「全部替换？」
        .sheet(isPresented: Binding(get: { health.dietSave != nil }, set: { if !$0 { health.dietSave = nil } })) {
            DietSaveSheet(model: health).environmentObject(model).presentationDetents([.large])
        }
        .alert(health.applyAsk?.title ?? "", isPresented: Binding(get: { health.applyAsk != nil }, set: { if !$0 { health.applyAsk = nil } })) {
            Button("取消", role: .cancel) { health.applyAsk = nil }
            Button("全部替换", role: .destructive) { if let a = health.applyAsk?.action { health.performApply(a) } }
        } message: { Text(health.applyAsk?.note ?? "") }
        // mock v7 §9: Mine → 模板 → 改
        .sheet(isPresented: Binding(get: { health.templateEdit != nil }, set: { if !$0 { health.templateEdit = nil } })) {
            TemplateEditSheet(model: health).environmentObject(model).presentationDetents([.large])
        }
        // mock v7 §5: 保存变体 / 保存训练 after a training or from 训练历史
        .sheet(isPresented: Binding(get: { health.saveFlow != nil }, set: { if !$0 { health.saveFlow = nil } })) {
            SaveFlowSheet(model: health).environmentObject(model).presentationDetents([.large])
        }
        // 家当 (mock v6): 区域 ⚙ and 「新区域 / 编辑区域」 (on the page or inside 区域 ⚙)
        .fullScreenCover(isPresented: $finance.areasOpen) { StockAreasPage(model: finance).environmentObject(model) }
        .overlay { if !finance.areasOpen, let d = finance.areaForm { AreaFormDialog(model: finance, draft: d).id(d.id?.rawValue ?? "new") } }
        .onAppear { health.showPendingNotice() }
        .fullScreenCover(isPresented: $health.sessionPresented) { SessionView(model: health).environmentObject(model) }
        .onChange(of: phase) { p in
            if p == .background { health.didEnterBackground() }
            else if p == .active {
                health.refreshToday(); health.didBecomeActive(); finance.refreshToday(); mind.refreshToday()
                Task { await health.reload(); await mind.reload() }        // changes made elsewhere (admin)
                Task { await proposals.load(quiet: true) }
            }
        }
        .alert("Could not save", isPresented: Binding(get: { model.error != nil || health.error != nil || finance.error != nil || mind.error != nil },
                                                       set: { if !$0 { model.error = nil; health.error = nil; finance.error = nil; mind.error = nil } })) {
            Button("OK") { model.error = nil; health.error = nil; finance.error = nil; mind.error = nil }
        } message: { Text(model.error ?? health.error ?? finance.error ?? mind.error ?? "") }
    }
}
struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var health: HealthController
    @ObservedObject var finance: FinanceController
    @ObservedObject var mind: MindController
    @ObservedObject var proposals: ProposalsController
    var t: Theme { model.theme }
    var body: some View {
        HStack { Text("今天心情"); Spacer(); Text(HealthDate.short(health.today)) }.font(.caption).foregroundStyle(t.muted)
        MoodRow(model: mind)
        ProposalHomeCard(model: proposals)
        // Spec: Health | Mind in one row, Finance across the whole row (钱袋 | 家当), Connect in its own row.
        HStack(alignment: .top, spacing: 13) {
            tile("health", "↗", "Health", "Train · Diet · Mine", live: true)
            MindTile(model: mind)
        }.padding(.top, 2)
        if model.showsFinance { FinanceBlock(model: finance) }          // 第一版不上线钱袋 / 家当 (2026-12-18)
        HStack(alignment: .top, spacing: 13) {
            tile("connect", "⋈", "Connect", "Soon", live: false)
            Color.clear.frame(maxWidth: .infinity)
        }
    }
    /// Mock tile: main button, a stats row for live modules, and an icon row of Import / Export / Clear.
    /// Clear (2026-11-29) asks first, then deletes everything in Health (ClearHealthDialog).
    func tile(_ id: String, _ symbol: String, _ title: String, _ subtitle: String, live: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { if live { model.selectTab("Train") } } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(symbol).font(.system(size: 25)).padding(.bottom, 14)
                    Text(title).font(.system(size: 18, weight: .medium))
                    Text(subtitle).font(.system(size: 10)).foregroundStyle(live ? t.lime : t.muted)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 12)
            }.disabled(!live).accessibilityIdentifier("tile.\(id)")
            if live {
                let w = health.weekSummary
                HStack { Text("\(w.sessions) sessions · 7d"); Spacer(); Text("\(w.minutes) min") }
                    .font(.system(size: 10)).foregroundStyle(t.lime).padding(.horizontal, 20).padding(.bottom, 12).accessibilityIdentifier("health.stats")
            }
            HStack(spacing: 4) {
                action("Import", "square.and.arrow.down", "\(id).import", live) { model.openImport() }
                action("Export", "square.and.arrow.up", "\(id).export", live) { model.openExport() }
                action("Clear", "trash", "\(id).clear", live) { health.clearAllAsk = true }
            }.padding(10).overlay(alignment: .top) { (live ? Color.white.opacity(0.15) : t.line).frame(height: 1) }
        }
        .background(live ? t.accent : t.paper, in: RoundedRectangle(cornerRadius: 22)).foregroundStyle(live ? t.paper : t.ink)
        .opacity(live ? 1 : 0.65)
    }
    func action(_ label: String, _ icon: String, _ id: String, _ enabled: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(maxWidth: .infinity, minHeight: 34)
                .background(enabled ? Color.white.opacity(0.12) : t.soft.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
        }.disabled(!enabled || model.busy).accessibilityLabel(label).accessibilityIdentifier(id)
    }
}

extension View {
    /// Number pads have no return key: a 「完成」 bar above the keyboard closes it (values are kept as typed).
    func keyboardDoneBar() -> some View {
        NavigationStack {
            self.toolbar(.hidden, for: .navigationBar).toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                        .accessibilityIdentifier("keyboard.done")
                }
            }
        }
    }
}

/// A page with sub-tabs (Diet: Meals / Prep; Mine: 动作 … 目标). The title and the sub-tab buttons stay on top;
/// every sub-tab has its own scroll view, created when first opened and kept while switching (hidden, not rebuilt),
/// so each keeps its own scroll position.
struct SubTabPage<Tab: Hashable, Header: View, Content: View>: View {
    let tabs: [Tab]
    let selection: Tab
    @ViewBuilder var header: Header
    @ViewBuilder var content: (Tab) -> Content
    @State private var opened: Set<Tab> = []
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) { header }
                .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 12).frame(maxWidth: 500)
            ZStack(alignment: .top) {
                ForEach(tabs, id: \.self) { tab in
                    if tab == selection || opened.contains(tab) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) { content(tab) }
                                .padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 24).frame(maxWidth: 500)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .opacity(tab == selection ? 1 : 0)
                        .allowsHitTesting(tab == selection)
                        .accessibilityHidden(tab != selection)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(model.theme.background)
        .onAppear { opened.insert(selection) }
        .onChange(of: selection) { opened.insert($0) }
    }
}

/// One page of the shell with its own scroll view.
struct TabPage<Content: View>: View {
    @ViewBuilder var content: Content
    @EnvironmentObject var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }.padding(24).frame(maxWidth: 500)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(model.theme.background)
    }
}
