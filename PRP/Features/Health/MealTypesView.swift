import SwiftUI
import HealthModel
import HealthDomain

/// 「餐次 ⚙」 (docs/mocks/PRP_UI_Mock_v3_Edit.html §4): drag ≡ to reorder, tap a name to rename, the switch shows / hides.
/// Built-in ones can't be deleted; custom ones can while unused. Every change is saved at once.
struct MealTypesPage: View {
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    @State private var names: [String: String] = [:]      // typed names not saved yet
    @State private var newName = ""
    @FocusState private var focus: String?
    var t: Theme { app.theme }

    var body: some View {
        Remote(model, "v1/health/meal-types", as: [MealTypeRow].self) { rows in content(rows) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(t.background.ignoresSafeArea())
    }

    @ViewBuilder func content(_ rows: [MealTypeRow]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("餐次").font(.system(size: 20, weight: .semibold))
                Spacer()
                Button("完成") { commitNames(); model.mealTypesOpen = false }.prpButton(t, small: true).accessibilityIdentifier("mealTypes.done")
            }.padding(.horizontal, 20).padding(.vertical, 12)
            List {
                Section {
                    ForEach(rows) { r in row(r) }
                        .onMove { from, to in
                            var ids = rows.map(\.id); ids.move(fromOffsets: from, toOffset: to); model.moveMealTypes(ids)
                        }
                } header: {
                    Text("拖动 ≡ 排序；点名称改名。隐藏的餐次不在 Diet 页和整天计划里出现，已有记录在历史里照常显示。")
                        .font(.system(size: 12)).textCase(nil)
                }.listRowBackground(t.paper)
                Section {
                    HStack(spacing: 8) {
                        TextField("新餐次，例如 下午茶", text: $newName).textFieldStyle(.roundedBorder)
                            .submitLabel(.done).onSubmit(add).accessibilityIdentifier("mealTypes.new")
                        Button("添加", action: add).prpButton(t, small: true).accessibilityIdentifier("mealTypes.add")
                    }
                } footer: {
                    Text("名称 1–12 字，不能重名。自定义餐次用过之后只能隐藏。").font(.system(size: 11))
                }.listRowBackground(t.paper)
            }
            .listStyle(.insetGrouped).scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(t.background.ignoresSafeArea())
        .onChange(of: focus) { [focus] _ in if let id = focus { commitName(id) } }     // left a name field
    }

    @ViewBuilder func row(_ r: MealTypeRow) -> some View {
        HStack(spacing: 8) {
            TextField("名称", text: Binding(get: { names[r.id] ?? r.name }, set: { names[r.id] = $0 }))
                .font(.system(size: 14)).focused($focus, equals: r.id).submitLabel(.done).onSubmit { commitName(r.id) }
                .accessibilityIdentifier("mealTypes.name.\(r.id)")
            if r.builtIn {
                StatusPill(text: "内置", style: .planned)
            } else if r.canDelete {
                Button("删除") { names[r.id] = nil; model.deleteMealType(r.id) }.buttonStyle(.borderless)
                    .font(.system(size: 12)).foregroundStyle(HealthColors.warn).accessibilityIdentifier("mealTypes.delete.\(r.id)")
            }
            Toggle("显示", isOn: Binding(get: { !r.hidden }, set: { model.setMealTypeHidden(r.id, !$0) }))
                .labelsHidden().tint(t.accent).accessibilityIdentifier("mealTypes.shown.\(r.id)")
        }
        .opacity(r.hidden ? 0.6 : 1)
    }

    func commitName(_ id: String) {
        guard let typed = names[id] else { return }
        names[id] = nil                                       // saved, or back to the current name on an error
        model.renameMealType(id, typed)
    }

    func commitNames() { names.keys.forEach(commitName) }

    func add() {
        model.addMealType(newName) { newName = "" }
    }
}
