import Foundation
import SwiftUI
import CloudCore

/// `GET /v1/proposals`: one area (训练 / 饮食 / 营养目标 / 一念) with everything the AI proposed in it as one change.
struct ProposalArea: Decodable, Identifiable {
    struct Proposal: Decodable, Identifiable { var id: String; var note: String; var ok: Bool; var message: String? }
    struct Change: Decodable, Identifiable {
        enum Action: String, Decodable { case add, change, delete }
        var kind: String; var rowId: String; var action: Action
        var kindName: String; var label: String; var beforeLines: [String]; var afterLines: [String]
        var id: String { kind + "/" + rowId }
        enum CodingKeys: String, CodingKey { case kind, rowId = "id", action, kindName, label, beforeLines, afterLines }
    }
    var area: String; var title: String; var proposals: [Proposal]; var changes: [Change]
    /// Stands for exactly this preview; sent back when approving, so nothing else can be written.
    var token: String
    var id: String { area }
    /// One line for Home: why, in the AI's words, else what it touches.
    var summary: String {
        proposals.first { $0.ok && !$0.note.isEmpty }?.note ?? changes.first?.label ?? "不能执行"
    }
}

/// `GET /v1/agent-tokens`.
struct AgentToken: Decodable, Identifiable {
    var id: String; var name: String; var createdAt: String; var lastUsedAt: String?; var revokedAt: String?
}

/// 待确认: what the AI proposed. The backend works out each area's combined change and its texts; nothing reaches the
/// user's data until an area is approved here.
@MainActor
final class ProposalsController: ObservableObject {
    @Published private(set) var areas: [ProposalArea] = []
    @Published private(set) var tokens: [AgentToken] = []
    @Published private(set) var loaded = false
    /// The area being approved or rejected.
    @Published private(set) var busy: String?
    @Published var open = false
    /// The area to show first when the page opens (a row on Home was tapped).
    private(set) var focus: String?
    @Published var message: String?
    /// A new token, shown once.
    @Published var newToken: String?

    let api: API
    /// Data was written: Health (or 一念) reads it again.
    var onApproved: (_ area: String) async -> Void = { _ in }
    var onSignedOut: () -> Void = {}

    init(api: API) { self.api = api }

    /// How many changes wait (the number on Home; the rows below it add up to this).
    var count: Int { areas.reduce(0) { $0 + $1.changes.count } }

    func show(_ area: String?) { focus = area; open = true }

    /// `quiet`: on start and when the App comes back, a failure only leaves the list as it was.
    func load(quiet: Bool = false) async {
        struct Answer: Decodable { var areas: [ProposalArea] }
        do {
            let a: Answer = try await api.get("v1/proposals")
            areas = a.areas; loaded = true
        } catch { failed(error, quiet: quiet) }
    }

    func approve(_ a: ProposalArea) async {
        struct Answer: Decodable { var approved: Int; var failed: Int }
        await run(a) {
            let r: Answer = try await self.api.compute("v1/proposals/areas/\(a.area)/approve", ["token": a.token])
            await self.onApproved(a.area)
            return r.failed > 0 ? "\(a.title)已写入，\(r.failed) 条不能执行，已跳过" : "\(a.title)已写入"
        }
    }

    func reject(_ a: ProposalArea, reason: String) async {
        struct Answer: Decodable { var rejected: Int }
        let r = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        await run(a) {
            let _: Answer = try await self.api.compute("v1/proposals/areas/\(a.area)/reject", r.isEmpty ? [:] : ["reason": r])
            return "\(a.title)已拒绝"
        }
    }

    /// One decision at a time; then the list is read again (after a 409 that shows the new preview).
    private func run(_ a: ProposalArea, _ work: @escaping () async throws -> String) async {
        guard busy == nil else { return }
        busy = a.area; message = nil
        do { message = try await work() } catch { failed(error, quiet: false) }
        await load(quiet: true)
        busy = nil
    }

    // MARK: AI 连接

    func loadTokens() async {
        struct Answer: Decodable { var tokens: [AgentToken] }
        do { let a: Answer = try await api.get("v1/agent-tokens"); tokens = a.tokens.filter { $0.revokedAt == nil } }
        catch { failed(error, quiet: false) }
    }

    func createToken(name: String) async {
        struct Answer: Decodable { var token: String }
        message = nil
        do { let a: Answer = try await api.compute("v1/agent-tokens", ["name": name]); newToken = a.token }
        catch { failed(error, quiet: false) }
        if newToken != nil { await loadTokens() }
    }

    func revoke(_ t: AgentToken) async {
        message = nil
        do { try await api.delete("v1/agent-tokens/\(t.id)"); await loadTokens() } catch { failed(error, quiet: false) }
    }

    private func failed(_ error: Error, quiet: Bool) {
        if (error as? CloudError) == .signedOut { onSignedOut(); return }
        if !quiet { message = (error as? CloudError)?.message ?? error.localizedDescription }
    }
}
