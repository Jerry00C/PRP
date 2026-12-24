import Foundation
import SwiftUI
import AccountDomain
import AccountClient

/// 账号 (docs/mocks/PRP_UI_Mock_v8_Auth.html, 2026-12-18): login, invite-code register, account page, logout,
/// delete account. Health and 一念 are in the cloud (2026-12-18): signing out closes them, deleting the account deletes
/// them. There is no password reset in the App.
@MainActor
final class AccountController: ObservableObject {
    enum Screen { case login, register, welcome }

    @Published private(set) var session: AccountSession?
    @Published var screen = Screen.login
    @Published var busy = false
    @Published var error: String?
    @Published var loginEmail = ""
    @Published var loginPassword = ""
    @Published var form = RegisterForm()
    /// Field errors are shown after the first 注册 tap, or the server's answer for that field.
    @Published var showFieldErrors = false
    @Published var serverFieldError: (RegisterForm.Field, String)?
    @Published var logoutAsk = false
    @Published var deleteAsk = false
    @Published var toast: String?

    private let service: AccountService

    init(service: AccountService) {
        self.service = service
        session = service.session
    }

    /// The login / register / welcome pages are shown instead of the App.
    var showsAuth: Bool { session == nil || screen == .welcome }

    var canLogin: Bool { AccountRules.canLogin(email: loginEmail, password: loginPassword) && !busy }

    func fieldError(_ f: RegisterForm.Field) -> String? {
        if let (field, message) = serverFieldError, field == f { return message }
        return showFieldErrors ? AccountRules.registerErrors(form)[f] : nil
    }

    func open(_ s: Screen) { screen = s; error = nil; showFieldErrors = false; serverFieldError = nil }

    func signIn() async {
        guard canLogin else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            session = try await service.signIn(email: loginEmail, password: loginPassword)
            loginPassword = ""; screen = .login
        } catch { self.error = Self.text(error) }
    }

    func register() async {
        showFieldErrors = true; serverFieldError = nil; error = nil
        guard AccountRules.canRegister(form), !busy else { return }
        busy = true
        defer { busy = false }
        do {
            session = try await service.register(form)
            loginEmail = AccountRules.email(form.email)
            form = RegisterForm(); showFieldErrors = false
            screen = .welcome
        } catch let e as AccountError {
            switch e {
            case .invalidCode: serverFieldError = (.code, e.message)
            case .emailTaken: serverFieldError = (.email, e.message)
            case .weakPassword: serverFieldError = (.password, e.message)
            default: error = e.message
            }
        } catch { self.error = Self.text(error) }
    }

    func finishWelcome() { screen = .login }

    func setName(_ name: String) async -> Bool {
        if let e = AccountRules.nameError(name) { error = e; return false }
        busy = true; error = nil
        defer { busy = false }
        do { try await service.setName(name); session = service.session; toast = "已保存"; return true }
        catch { self.error = Self.text(error); session = service.session; return false }
    }

    func signOut() async {
        await service.signOut()
        logoutAsk = false; session = nil; screen = .login; error = nil
    }

    func deleteAccount() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            try await service.deleteAccount()
            deleteAsk = false; session = nil; screen = .login; loginEmail = ""
        } catch { self.error = Self.text(error); session = service.session }
    }

    static func text(_ e: Error) -> String { (e as? AccountError)?.message ?? e.localizedDescription }
}
