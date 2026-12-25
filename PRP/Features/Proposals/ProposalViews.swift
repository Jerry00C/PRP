import SwiftUI
import UIKit

private let warn = Color(red: 0.69, green: 0.39, blue: 0.25)

/// Home, above Health and 一念: one line saying the AI wants to change something. The arrow folds out a row per area;
/// a tap anywhere else opens the page. With no proposal it says 0 and does nothing.
struct ProposalHomeCard: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: ProposalsController
    @State var expanded = false
    var body: some View {
        let t = app.theme
        let none = model.areas.isEmpty, open = expanded && !none
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button { model.show(nil) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles").font(.system(size: 14, weight: .semibold)).foregroundStyle(none ? t.muted : t.accent)
                        Text("AI 待确认").font(.system(size: 15, weight: .semibold))
                        if model.loaded {                                        // not read yet (offline): no number, rather than a wrong 0
                            Text("\(model.count)").font(.system(size: 11, weight: .bold)).foregroundStyle(none ? t.muted : t.paper)
                                .padding(.horizontal, 7).frame(minWidth: 20, minHeight: 20).background(none ? t.soft : t.accent, in: Capsule())
                        }
                        Spacer()
                        Text("确认后才写入").font(.system(size: 11)).foregroundStyle(t.muted)
                    }.padding(.leading, 18).padding(.trailing, none ? 18 : 0).frame(minHeight: 54).contentShape(Rectangle())
                }.disabled(none).accessibilityIdentifier("home.proposals")
                if !none { Button { withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() } } label: {
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(t.accent)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .frame(width: 30, height: 30).background(t.soft, in: Circle())
                        .frame(width: 54, height: 54).contentShape(Rectangle())
                }.accessibilityLabel(open ? "收起" : "展开").accessibilityIdentifier("home.proposals.expand") }
            }
            if open { ForEach(model.areas) { a in
                Button { model.show(a.area) } label: {
                    HStack(spacing: 12) {
                        AreaIcon(area: a.area, theme: t)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.title).font(.system(size: 14, weight: .medium))
                            Text(a.summary).font(.system(size: 12)).foregroundStyle(t.muted).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text("\(a.changes.count) 处").font(.system(size: 12)).foregroundStyle(t.muted)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(t.muted)
                    }.padding(.vertical, 10).overlay(alignment: .top) { t.line.frame(height: 1) }
                        .padding(.horizontal, 18).contentShape(Rectangle())
                }.accessibilityIdentifier("home.proposals.\(a.area)")
            } }
        }.padding(.bottom, open ? 6 : 0).buttonStyle(.plain).background(t.paper, in: RoundedRectangle(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(none ? t.line : t.accent.opacity(0.35), lineWidth: 1) }
            .onChange(of: none) { if $0 { expanded = false } }
    }
}

struct AreaIcon: View {
    let area: String
    let theme: Theme
    var body: some View {
        Image(systemName: name).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.accent)
            .frame(width: 34, height: 34).background(theme.lime, in: RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
    }
    var name: String {
        switch area { case "train": "dumbbell"; case "diet": "fork.knife"; case "target": "target"; case "mind": "leaf"; default: "sparkles" }
    }
}

/// 待确认: a card per area; an area is approved or rejected as a whole.
struct ProposalsPage: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: ProposalsController
    @State private var rejecting: ProposalArea?
    @State private var reason = ""
    var body: some View {
        let t = app.theme
        NavigationStack {
          ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("确认之前，AI 的改动不会写进你的数据。").font(.system(size: 12.5)).foregroundStyle(t.muted)
                    if model.areas.count > 1 {
                        HStack(spacing: 8) {
                            ForEach(model.areas) { a in
                                Button("\(a.title) \(a.changes.count)") { withAnimation { scroll.scrollTo(a.area, anchor: .top) } }
                                    .prpButton(t, .light, small: true).accessibilityIdentifier("proposals.jump.\(a.area)")
                            }
                        }
                    }
                    if let m = model.message {
                        Text(m).font(.system(size: 13)).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(t.soft, in: RoundedRectangle(cornerRadius: 12)).accessibilityIdentifier("proposals.message")
                    }
                    if model.areas.isEmpty {
                        if model.loaded {
                            Text("没有待确认的提议").foregroundStyle(t.muted).frame(maxWidth: .infinity).padding(.vertical, 60)
                                .accessibilityIdentifier("proposals.empty")
                        } else if model.message == nil { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 60) }
                    }
                    ForEach(model.areas) { a in
                        ProposalAreaCard(area: a, busy: model.busy == a.area, locked: model.busy != nil,
                                         approve: { Task { await model.approve(a) } },
                                         reject: { reason = ""; rejecting = a }).id(a.area)
                    }
                }.padding(20).frame(maxWidth: 500).frame(maxWidth: .infinity)
            }
            .refreshable { await model.load() }
            .task { if let a = model.focus { scroll.scrollTo(a, anchor: .top) } }      // opened from an area's row on Home
          }
            .background(t.background.ignoresSafeArea())
            .navigationTitle("待确认").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { model.open = false }.accessibilityIdentifier("proposals.done") } }
            .alert("拒绝\(rejecting?.title ?? "")的全部改动？", isPresented: Binding(get: { rejecting != nil }, set: { if !$0 { rejecting = nil } }),
                   presenting: rejecting) { a in
                TextField("原因（可不填）", text: $reason)
                Button("取消", role: .cancel) {}
                Button("拒绝", role: .destructive) { let r = reason; Task { await model.reject(a, reason: r) } }
            } message: { _ in Text("你的数据不变。") }
        }
        .foregroundStyle(t.ink).tint(t.accent)
        .task { model.message = nil; await model.load() }
    }
}

struct ProposalAreaCard: View {
    @EnvironmentObject var app: AppModel
    let area: ProposalArea
    let busy: Bool, locked: Bool
    let approve: () -> Void, reject: () -> Void
    var body: some View {
        let t = app.theme
        Card(theme: t) {
            HStack(spacing: 10) {
                AreaIcon(area: area.area, theme: t)
                Text(area.title).font(.system(size: 18, weight: .semibold))
                Spacer()
                Text("\(area.changes.count) 处改动").font(.system(size: 12)).foregroundStyle(t.muted)
            }
            let notes = area.proposals.filter { $0.ok && !$0.note.isEmpty }
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("AI 的说明").font(.system(size: 11, weight: .semibold)).foregroundStyle(t.muted)
                    ForEach(notes) { Text("· \($0.note)").font(.system(size: 13)) }
                }
            }
            ForEach(area.changes) { ProposalChangeRow(change: $0) }
            ForEach(area.proposals.filter { !$0.ok }) { p in
                Text("不能执行，会跳过：\(p.note.isEmpty ? "" : p.note + "，")\(p.message ?? "")").font(.system(size: 12)).foregroundStyle(warn)
            }
            HStack(spacing: 10) {
                Button("拒绝", action: reject).prpButton(t, .ghost, block: true).accessibilityIdentifier("proposals.reject.\(area.area)")
                Button(busy ? "处理中…" : area.changes.isEmpty ? "知道了" : "全部确认", action: approve).prpButton(t, block: true)
                    .accessibilityIdentifier("proposals.approve.\(area.area)")
            }.disabled(locked)
        }.accessibilityElement(children: .contain).accessibilityIdentifier("proposals.area.\(area.area)")
    }
}

/// One record: what it is, 原来 and 改成 apart, then what stays.
struct ProposalChangeRow: View {
    @EnvironmentObject var app: AppModel
    let change: ProposalArea.Change
    var body: some View {
        let t = app.theme
        let gone = change.beforeLines.filter { !change.afterLines.contains($0) }
        let new = change.afterLines.filter { !change.beforeLines.contains($0) }
        let same = change.afterLines.filter { change.beforeLines.contains($0) }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                KindTag(text: action, color: change.action == .delete ? warn : t.accent)
                Text(change.kindName).font(.system(size: 11)).foregroundStyle(t.muted)
            }
            Text(change.label).font(.system(size: 15, weight: .semibold))
            if !gone.isEmpty { block(change.action == .delete ? "删除" : new.isEmpty ? "去掉" : "原来", gone, tint: warn, fill: warn.opacity(0.1)) }
            if !new.isEmpty { block(change.action == .add ? "新增" : gone.isEmpty ? "加上" : "改成", new, tint: t.accent, fill: t.lime) }
            if gone.isEmpty && new.isEmpty && change.action == .change { Text("顺序有改动").foregroundStyle(t.muted) }
            if !same.isEmpty { Text("不变：" + same.joined(separator: "、")).font(.system(size: 11.5)).foregroundStyle(t.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .font(.system(size: 13.5)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14)
        .overlay(alignment: .top) { t.line.frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
    func block(_ title: String, _ lines: [String], tint: Color, fill: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint).frame(width: 26, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) { ForEach(Array(lines.enumerated()), id: \.offset) { Text($0.element) } }
            Spacer(minLength: 0)
        }.padding(.horizontal, 12).padding(.vertical, 10).background(fill, in: RoundedRectangle(cornerRadius: 10))
    }
    var action: String { switch change.action { case .add: "新增"; case .change: "修改"; case .delete: "删除" } }
}

/// 账号 → AI 连接: the keys an AI signs in with. A key can read and propose, never write.
struct AIConnectPage: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: ProposalsController
    @State private var name = ""
    @State private var working = false
    @State private var copied = false
    @State private var revoking: AgentToken?
    var body: some View {
        let t = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("AI 用密钥连接 PRP。它能读你的训练、饮食和一念，也能提议改动；改动要你确认后才会写入。")
                    .font(.system(size: 12.5)).foregroundStyle(t.muted)
                if let key = model.newToken {
                    Card(theme: t, fill: t.lime) {
                        Text("新密钥（只显示这一次）").font(.system(size: 14, weight: .semibold))
                        Text(key).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).accessibilityIdentifier("ai.newKey")
                        HStack(spacing: 10) {
                            Button(copied ? "已复制" : "复制") {
                                // can be pasted on the Mac too; leaves the clipboard after 5 minutes
                                UIPasteboard.general.setItems([["public.utf8-plain-text": key]],
                                                              options: [.expirationDate: Date().addingTimeInterval(300)])
                                copied = true
                            }.prpButton(t, small: true).accessibilityIdentifier("ai.copy")
                            Button("我存好了") { model.newToken = nil; copied = false }.prpButton(t, .ghost, small: true)
                        }
                    }
                } else {
                    Card(theme: t) {
                        AuthField(label: "新建密钥", placeholder: "给它起个名字，例如 Claude", text: $name, id: "ai.name")
                        Button(working ? "新建中…" : "新建") {
                            working = true
                            Task { await model.createToken(name: name.trimmingCharacters(in: .whitespaces)); working = false
                                if model.newToken != nil { name = "" } }
                        }.prpButton(t, small: true).disabled(working || name.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("ai.create")
                    }
                }
                if let m = model.message { Text(m).font(.system(size: 12)).foregroundStyle(warn) }
                ForEach(model.tokens) { k in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(k.name).font(.system(size: 14, weight: .medium))
                            Text(k.lastUsedAt.map { "上次使用 \($0.prefix(10))" } ?? "还没用过").font(.system(size: 11.5)).foregroundStyle(t.muted)
                        }
                        Spacer()
                        Button("撤销") { revoking = k }.font(.system(size: 13)).foregroundStyle(warn)
                    }.padding(16).background(t.paper, in: RoundedRectangle(cornerRadius: 16))
                }
            }.padding(20)
        }
        .background(t.background.ignoresSafeArea()).navigationTitle("AI 连接").navigationBarTitleDisplayMode(.inline)
        .task { model.message = nil; await model.loadTokens() }
        .onDisappear { model.newToken = nil }
        .confirmationDialog("撤销「\(revoking?.name ?? "")」？", isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
                            titleVisibility: .visible, presenting: revoking) { k in
            Button("撤销", role: .destructive) { Task { await model.revoke(k) } }
        } message: { _ in Text("用这个密钥的 AI 马上不能再连接。已经提的改动还在「待确认」里。") }
    }
}
