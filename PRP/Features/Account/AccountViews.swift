import SwiftUI
import AccountDomain

// 账号 pages (docs/mocks/PRP_UI_Mock_v8_Auth.html, 2026-12-18).

/// Shown instead of the App while signed out (and once after registering).
struct AuthView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var account: AccountController
    var body: some View {
        Group {
            switch account.screen {
            case .login: LoginView(account: account)
            case .register: RegisterView(account: account)
            case .welcome: WelcomeView(account: account)
            }
        }.background(app.theme.background.ignoresSafeArea())
    }
}

struct AuthField: View {
    @EnvironmentObject var app: AppModel
    let label: String
    let placeholder: String
    @Binding var text: String
    var secure = false
    var hint: String? = nil
    var error: String? = nil
    var id: String
    var kind: UITextContentType? = nil
    @State private var reveal = false
    var body: some View {
        let t = app.theme
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 11, weight: .semibold)).tracking(1).foregroundStyle(t.muted)
            HStack {
                Group {
                    if secure && !reveal { SecureField(placeholder, text: $text) }
                    else { TextField(placeholder, text: $text) }
                }
                .textContentType(kind).textInputAutocapitalization(.never).autocorrectionDisabled()
                .keyboardType(kind == .emailAddress || kind == .username ? .emailAddress : .default)
                .font(.system(size: 15)).accessibilityIdentifier(id)
                if secure {
                    Button(reveal ? "隐藏" : "显示") { reveal.toggle() }.font(.system(size: 13)).foregroundStyle(t.muted)
                        .accessibilityIdentifier(id + ".reveal")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 13)
            .background(error == nil ? t.paper : Color(red: 0.976, green: 0.925, blue: 0.906), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(error == nil ? t.line : Color(red: 0.69, green: 0.39, blue: 0.25)))
            if let error {
                Text(error).font(.system(size: 12)).foregroundStyle(Color(red: 0.69, green: 0.39, blue: 0.25)).accessibilityIdentifier(id + ".error")
            } else if let hint {
                Text(hint).font(.system(size: 11.5)).foregroundStyle(t.muted)
            }
        }
    }
}

private let warn = Color(red: 0.69, green: 0.39, blue: 0.25)

struct LoginView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var account: AccountController
    var body: some View {
        let t = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("PRP").font(.system(size: 15, weight: .bold)).tracking(2).foregroundStyle(t.paper)
                        .frame(width: 58, height: 58).background(t.ink, in: RoundedRectangle(cornerRadius: 18))
                        .accessibilityIdentifier("prp.wordmark")
                    Text("欢迎回来").font(.system(size: 30, weight: .semibold)).tracking(-1)
                }.padding(.top, 40).padding(.bottom, 6)
                AuthField(label: "邮箱", placeholder: "you@example.com", text: $account.loginEmail, id: "auth.email", kind: .username)
                AuthField(label: "密码", placeholder: "至少 8 位", text: $account.loginPassword, secure: true, id: "auth.password", kind: .password)
                Text("忘记密码请联系管理员重设").font(.system(size: 11.5)).foregroundStyle(t.muted).frame(maxWidth: .infinity, alignment: .trailing)
                if let e = account.error {
                    Text(e).font(.system(size: 12)).foregroundStyle(warn).accessibilityIdentifier("auth.error")
                }
                Button(account.busy ? "登录中…" : "登录") { Task { await account.signIn() } }
                    .prpButton(t, block: true).disabled(!account.canLogin).accessibilityIdentifier("auth.login")
                HStack(spacing: 4) {
                    Text("还没有账号？").foregroundStyle(t.muted)
                    Button("用邀请码注册") { account.open(.register) }.fontWeight(.semibold).accessibilityIdentifier("auth.toRegister")
                }.font(.system(size: 13)).frame(maxWidth: .infinity).padding(.top, 30)
            }.padding(.horizontal, 24).padding(.bottom, 24)
        }.scrollDismissesKeyboard(.interactively)
    }
}

struct RegisterView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var account: AccountController
    var body: some View {
        let t = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button("‹ 登录") { account.open(.login) }.font(.system(size: 14)).accessibilityIdentifier("reg.back").padding(.top, 10)
                Text("创建账号").font(.system(size: 26, weight: .semibold)).tracking(-0.8)
                Text("需要邀请码。没有的话问一下给你 App 的人。").font(.system(size: 12.5)).foregroundStyle(t.muted)
                AuthField(label: "邀请码", placeholder: "PRP-XXXX-XX", text: $account.form.code, error: account.fieldError(.code), id: "reg.code")
                AuthField(label: "名字", placeholder: "怎么称呼你", text: $account.form.name, hint: "显示在首页问候里，之后可以改",
                          error: account.fieldError(.name), id: "reg.name", kind: .name)
                AuthField(label: "邮箱", placeholder: "you@example.com", text: $account.form.email, error: account.fieldError(.email),
                          id: "reg.email", kind: .emailAddress)
                AuthField(label: "密码", placeholder: "至少 8 位", text: $account.form.password, secure: true, hint: "至少 8 位",
                          error: account.fieldError(.password), id: "reg.password")
                AuthField(label: "再输一次密码", placeholder: "", text: $account.form.confirm, secure: true,
                          error: account.fieldError(.confirm), id: "reg.confirm")
                if let e = account.error {
                    Text(e).font(.system(size: 12)).foregroundStyle(warn).accessibilityIdentifier("auth.error")
                }
                Button(account.busy ? "注册中…" : "注册") { Task { await account.register() } }
                    .prpButton(t, block: true).disabled(account.busy).padding(.top, 10).accessibilityIdentifier("reg.submit")
            }.padding(.horizontal, 24).padding(.bottom, 24)
        }.scrollDismissesKeyboard(.interactively)
    }
}

struct WelcomeView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var account: AccountController
    var body: some View {
        let t = app.theme
        VStack(spacing: 14) {
            Spacer()
            Text("🌱").font(.system(size: 44))
            Text("欢迎，\(account.session?.name ?? "")").font(.system(size: 26, weight: .semibold)).accessibilityIdentifier("welcome.title")
            Text("账号已经建好，已经登录。")
                .font(.system(size: 12.5)).foregroundStyle(t.muted).multilineTextAlignment(.center)
            Spacer()
            Button("开始使用") { account.finishWelcome() }.prpButton(t, block: true).accessibilityIdentifier("welcome.continue")
        }.padding(24)
    }
}

/// Mine, above the tabs: who is signed in; opens the account page.
struct ProfileCard: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var account: AccountController
    @State private var open = false
    var body: some View {
        let t = app.theme
        if let s = account.session {
            Button { open = true } label: {
                HStack(spacing: 12) {
                    Text(String((s.name ?? s.email).prefix(1)).uppercased()).font(.system(size: 16, weight: .bold))
                        .frame(width: 40, height: 40).background(t.lime, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name ?? "—").font(.system(size: 15, weight: .semibold))
                        Text(s.email).font(.system(size: 12)).foregroundStyle(t.muted)
                    }
                    Spacer()
                    Text("›").foregroundStyle(t.muted)
                }.padding(.horizontal, 16).padding(.vertical, 12).background(t.paper, in: RoundedRectangle(cornerRadius: 18))
            }.buttonStyle(.plain).accessibilityIdentifier("mine.account")
            .sheet(isPresented: $open) { AccountPage(account: account).environmentObject(app) }
        }
    }
}

struct AccountPage: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var account: AccountController
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var word = ""
    var body: some View {
        let t = app.theme
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        AuthField(label: "名字", placeholder: "怎么称呼你", text: $name, id: "account.name", kind: .name)
                        Button("保存名字") { Task { _ = await account.setName(name) } }.prpButton(t, .light, small: true)
                            .disabled(AccountRules.name(name) == (account.session?.name ?? "") || account.busy)
                            .accessibilityIdentifier("account.saveName")
                    }.padding(16).background(t.paper, in: RoundedRectangle(cornerRadius: 20))
                    HStack {
                        Text("邮箱").foregroundStyle(t.muted)
                        Spacer()
                        Text(account.session?.email ?? "").accessibilityIdentifier("account.email")
                    }.font(.system(size: 14)).padding(16).background(t.paper, in: RoundedRectangle(cornerRadius: 20))
                    if let p = app.proposals {
                        NavigationLink { AIConnectPage(model: p).environmentObject(app) } label: {
                            HStack { Text("AI 连接"); Spacer(); Text("›").foregroundStyle(t.muted) }.font(.system(size: 14))
                                .padding(16).background(t.paper, in: RoundedRectangle(cornerRadius: 20))
                        }.buttonStyle(.plain).accessibilityIdentifier("account.ai")
                    }
                    Text("要改密码请联系管理员。").font(.system(size: 12)).foregroundStyle(t.muted)
                    if let e = account.error {
                        Text(e).font(.system(size: 12)).foregroundStyle(warn).accessibilityIdentifier("account.error")
                    }
                    Button("退出登录") { account.logoutAsk = true }.prpButton(t, .ghost, block: true).padding(.top, 24)
                        .accessibilityIdentifier("account.logout")
                    Button("删除账号") { word = ""; account.deleteAsk = true }.font(.system(size: 13)).foregroundStyle(warn)
                        .frame(maxWidth: .infinity).accessibilityIdentifier("account.delete")
                }.padding(20)
            }
            .background(t.background.ignoresSafeArea())
            .navigationTitle("账号").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() }.accessibilityIdentifier("account.done") } }
            .confirmationDialog("退出登录？", isPresented: $account.logoutAsk, titleVisibility: .visible) {
                Button("退出登录", role: .destructive) { dismiss(); Task { await account.signOut() } }.accessibilityIdentifier("account.logout.confirm")
            } message: { Text("训练、饮食和一念都存在云端，下次用同一个账号登录还在。") }
            .sheet(isPresented: $account.deleteAsk) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("删除账号？").font(.system(size: 18, weight: .semibold))
                    Text("账号会从服务器删除，不能恢复，你在云端的训练、饮食和一念记录也会一起删除。之后要用新的邀请码才能再注册。输入「删除」确认。")
                        .font(.system(size: 12.5)).foregroundStyle(t.muted)
                    TextField("删除", text: $word).padding(12).background(t.paper, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(t.line)).accessibilityIdentifier("account.delete.word")
                    if let e = account.error { Text(e).font(.system(size: 12)).foregroundStyle(warn) }
                    Button(account.busy ? "删除中…" : "删除账号") {
                        Task { await account.deleteAccount(); if account.session == nil { dismiss() } }
                    }.prpButton(t, .danger, block: true).disabled(!AccountRules.canDelete(confirmation: word) || account.busy)
                        .accessibilityIdentifier("account.delete.confirm")
                    Button("取消") { account.deleteAsk = false }.prpButton(t, .ghost, block: true)
                    Spacer()
                }.padding(22).presentationDetents([.medium]).background(t.background.ignoresSafeArea())
            }
        }
        .onAppear { name = account.session?.name ?? ""; account.error = nil }
    }
}
