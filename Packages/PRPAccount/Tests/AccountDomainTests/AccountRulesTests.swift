import XCTest
import AccountDomain

/// docs/mocks/PRP_UI_Mock_v8_Auth.html (2026-12-18): login and invite-code register checks in the App.
/// The server checks the code again; these only decide what the form shows.
final class AccountRulesTests: XCTestCase {
    func testLoginNeedsBothFields() {
        XCTAssertFalse(AccountRules.canLogin(email: "", password: "x"))
        XCTAssertFalse(AccountRules.canLogin(email: "a@b.co", password: ""))
        XCTAssertFalse(AccountRules.canLogin(email: "   ", password: "12345678"))
        XCTAssertTrue(AccountRules.canLogin(email: " a@b.co ", password: "1"))
    }

    func testEmailIsTrimmedAndLowercased() {
        XCTAssertEqual(AccountRules.email(" Lin@Example.COM "), "lin@example.com")
    }

    func testCodeNormalising() {
        XCTAssertEqual(AccountRules.normalizeCode(" prp-7k3q-m9 "), "PRP-7K3Q-M9")
        XCTAssertEqual(AccountRules.normalizeCode("prp 7k3q m9"), "PRP-7K3Q-M9")
        XCTAssertEqual(AccountRules.normalizeCode("PRP7K3QM9"), "PRP-7K3Q-M9")
        XCTAssertEqual(AccountRules.normalizeCode("7k3qm9"), "PRP-7K3Q-M9")
        XCTAssertEqual(AccountRules.normalizeCode("abc"), "ABC")                 // not our shape: sent as typed, server rejects
    }

    func testRegisterFieldErrors() {
        var f = RegisterForm(code: "PRP-7K3Q-M9", name: "小林", email: "lin@example.com", password: "12345678", confirm: "12345678")
        XCTAssertEqual(AccountRules.registerErrors(f), [:])
        XCTAssertTrue(AccountRules.canRegister(f))

        f.code = " "; f.name = ""; f.email = "lin"; f.password = "1234567"; f.confirm = "1234568"
        let e = AccountRules.registerErrors(f)
        XCTAssertEqual(e[.code], "填写邀请码")
        XCTAssertEqual(e[.name], "填写名字")
        XCTAssertEqual(e[.email], "邮箱格式不对")
        XCTAssertEqual(e[.password], "密码至少 8 位")
        XCTAssertEqual(e[.confirm], "两次密码不一样")
        XCTAssertFalse(AccountRules.canRegister(f))

        f = RegisterForm(code: "x", name: String(repeating: "名", count: 21), email: "a@b.co", password: "12345678", confirm: "12345678")
        XCTAssertEqual(AccountRules.registerErrors(f)[.name], "名字最多 20 个字")
    }

    func testNameCheck() {
        XCTAssertEqual(AccountRules.name("  Jerry "), "Jerry")
        XCTAssertNil(AccountRules.nameError("Jerry"))
        XCTAssertEqual(AccountRules.nameError("  "), "填写名字")
    }

    func testErrorMessages() {
        XCTAssertEqual(AccountError.wrongCredentials.message, "邮箱或密码不对")
        XCTAssertEqual(AccountError.network.message, "没有网络，连上后再试")
        XCTAssertEqual(AccountError.tooMany.message, "尝试太多次，请稍后再试")
        XCTAssertEqual(AccountError.invalidCode.message, "邀请码不对或已经用过了")
        XCTAssertEqual(AccountError.emailTaken.message, "这个邮箱已经注册过了，直接登录")
        XCTAssertEqual(AccountError.weakPassword.message, "密码至少 8 位")
        XCTAssertEqual(AccountError.notConfigured.message, "App 还没有连上服务器（缺少 Supabase 设置）")
    }

    func testDeleteNeedsTheWord() {
        XCTAssertFalse(AccountRules.canDelete(confirmation: "删"))
        XCTAssertTrue(AccountRules.canDelete(confirmation: " 删除 "))
    }
}
