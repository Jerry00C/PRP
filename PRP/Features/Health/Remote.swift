import SwiftUI
import CloudCore
import HealthModel
import HealthDomain

/// Shows what a backend read route answers; asks again after every write (`HealthController.version`) and when the
/// path or query changes. Until the first answer: a small spinner.
struct Remote<T: Decodable, Content: View>: View {
    @ObservedObject var model: HealthController
    let path: String
    var query: [URLQueryItem] = []
    @ViewBuilder var content: (T) -> Content
    @State private var value: T?

    init(_ model: HealthController, _ path: String, _ query: [URLQueryItem] = [], as type: T.Type = T.self,
         @ViewBuilder content: @escaping (T) -> Content) {
        self.model = model; self.path = path; self.query = query; self.content = content
    }

    var key: String { path + "?" + query.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&") + "#\(model.version)" }

    var body: some View {
        Group {
            if let value { content(value) } else { ProgressView().frame(maxWidth: .infinity).padding(8) }
        }
        .task(id: key) { if let v: T = await model.read(path, query) { value = v } }
    }
}

/// `GET /v1/health/days/{date}/meal-picks`: the meals to pick when saving a day.
struct MealPicks: Decodable { var picks: [MealPick]; var defaultPicked: [String] }

/// `POST /v1/health/macro`: the macros of some food items.
struct ItemsInput: Encodable { var items: [PortionItem] }

/// Shows what the backend computes from a draft being edited (totals, hints); asks again shortly after the draft
/// changes. Nothing is saved.
struct RemoteCompute<T: Decodable, Body: Encodable, Content: View>: View {
    @ObservedObject var model: HealthController
    let path: String
    let input: Body
    @ViewBuilder var content: (T?) -> Content
    @State private var value: T?

    init(_ model: HealthController, _ path: String, _ input: Body, as type: T.Type = T.self,
         @ViewBuilder content: @escaping (T?) -> Content) {
        self.model = model; self.path = path; self.input = input; self.content = content
    }

    var json: String { (try? JSONEncoder().encode(input)).map { String(decoding: $0, as: UTF8.self) } ?? "" }

    var body: some View {
        content(value)
            .task(id: json + "#\(model.version)") {
                try? await Task.sleep(nanoseconds: 250_000_000)                // typing: wait for a pause
                guard !Task.isCancelled, let b = try? API.body(input) else { return }
                if let v: T = await model.computed(path, b) { value = v }
            }
    }
}

/// `GET /v1/health/supersets/{id}`: the draft, how many workouts use it and how many of those have records.
struct SupersetEdit: Decodable {
    var draft: SupersetDraft; var uses: Int; var recorded: Int
    enum K: String, CodingKey { case uses, recorded }
    init(from d: Decoder) throws {
        draft = try SupersetDraft(from: d)
        let c = try d.container(keyedBy: K.self)
        uses = try c.decode(Int.self, forKey: .uses); recorded = try c.decode(Int.self, forKey: .recorded)
    }
}

/// `GET /v1/health/variants/{id}/history`: the latest records (text) and how many planned workouts use the variant.
struct VariantUse: Decodable { var history: [String]; var plannedUses: Int }

/// `GET /v1/health/history/meals`: the averages and the rows by week.
struct MealHistoryPage: Decodable {
    var averageKcal: String; var averageProtein: String; var loggedDays: String; var weeks: [MealWeek]
    struct MealWeek: Decodable { var monday: String; var title: String; var canSave: Bool; var rows: [MealHistoryRow] }
}

/// `GET /v1/health/days/{date}/diet`: what was logged that day and the day's target.
struct DayTotals: Decodable { var logged: Macro; var target: MacroTarget? }

extension HistoryRange {
    /// The query of the history routes: a preset, or from / to.
    var query: [URLQueryItem] {
        if let preset { return [URLQueryItem(name: "preset", value: preset.rawValue)] }
        return [URLQueryItem(name: "from", value: from), URLQueryItem(name: "to", value: to)]
    }
}

/// `GET /v1/health/foods`: how many foods per kind, and the rows of the chosen kind / tag / search.
struct FoodList: Decodable { var counts: FoodCounts; var rows: [FoodRow] }

/// `POST /v1/health/targets/preview`: the hint under the target fields and the P / C / F split.
struct TargetPreview: Decodable { var valid: Bool; var hint: String; var split: [SplitPart]? }

/// `GET /v1/health/targets/week`: only `ownDays` is used here.
struct TargetWeek: Decodable { var ownDays: Int }

/// `POST /v1/health/macro-weeks/{monday}/preview`.
struct MacroWeekPreviewInput: Encodable { var draft: MacroWeekDraft; var action: String? }
struct MacroWeekPreviewResult: Decodable { var draft: MacroWeekDraft; var warnings: [String?] }

/// The hint under kcal / P / C / F while typing a target.
struct TargetHint: View {
    @ObservedObject var model: HealthController
    let values: [String]
    var body: some View {
        RemoteCompute(model, "v1/health/targets/preview", MacroFields.input(values), as: TargetPreview.self) { p in
            SubText(p?.hint ?? "按 4 / 4 / 9 kcal 每克换算", size: 10)
        }
    }
}

/// `GET /v1/health/variants/{id}/form`: the variant's name and its settings as a form.
struct VariantFormAnswer: Decodable { var id: String; var categoryId: String; var name: String; var form: AdjustForm }

/// Like `Remote`, but the content shows at once with nil until the answer comes (or when it did not come):
/// for small parts of a screen that must not wait, e.g. 「上一次」 while training.
struct RemoteMaybe<T: Decodable, Content: View>: View {
    @ObservedObject var model: HealthController
    let path: String
    var query: [URLQueryItem] = []
    @ViewBuilder var content: (T?) -> Content
    @State private var value: T?

    init(_ model: HealthController, _ path: String, _ query: [URLQueryItem] = [], as type: T.Type = T.self,
         @ViewBuilder content: @escaping (T?) -> Content) {
        self.model = model; self.path = path; self.query = query; self.content = content
    }

    var key: String { path + "?" + query.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&") + "#\(model.version)" }

    var body: some View {
        content(value).task(id: key) { if let v: T = await model.read(path, query) { value = v } }
    }
}

/// An answer with `canEdit` next to its fields (the session details: whether 「编辑记录」 is offered).
struct Editable<T: Decodable>: Decodable {
    var value: T; var canEdit: Bool
    enum K: String, CodingKey { case canEdit }
    init(from d: Decoder) throws {
        value = try T(from: d)
        canEdit = try d.container(keyedBy: K.self).decode(Bool.self, forKey: .canEdit)
    }
}

/// `GET /v1/health/clear`: what 清除 would delete (nil: nothing left).
struct ClearSummary: Decodable { var summary: String? }
