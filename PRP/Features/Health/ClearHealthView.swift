import SwiftUI
import HealthDomain

/// Home → Health 🗑 Clear (2026-11-29): what will be deleted and what stays; 「清除」 needs a second tap.
struct ClearHealthDialog: View {
    @ObservedObject var model: HealthController
    @EnvironmentObject var app: AppModel
    @State private var armed = false
    var t: Theme { app.theme }
    var body: some View {
        DimDialog(theme: t) {
            Text("清除 Health 数据").font(.system(size: 20, weight: .semibold))
            Remote(model, "v1/health/clear", as: ClearSummary.self) { c in
                if let s = c.summary {
                    Text("会删除：\(s)").font(.system(size: 14, weight: .medium)).accessibilityIdentifier("clearHealth.summary")
                } else {
                    Text("Health 里已经没有记录了。").font(.system(size: 14, weight: .medium)).accessibilityIdentifier("clearHealth.summary")
                }
            }
            SubText("训练（计划、记录、进行中的）、动作库、饮食、食材、体重、备餐、macro 目标和自定义餐次全部删除，不能撤销。", size: 12)
            SubText("保留：单位设置和 Finance。不会再写入示例数据，之后可以 Import 动作库和计划文件，或在 App 里新建。", size: 12)
            SubText("Finance 里链接的 Health 食材要重新导入动作库文件才连得上；已 Log 的餐删掉后，结算也不再扣这些。", size: 12)
            HStack(spacing: 8) {
                Button("先导出") { model.clearAllAsk = false; app.openExport() }.prpButton(t, .ghost, small: true)
                    .accessibilityIdentifier("clearHealth.export")
                Spacer()
                Button("取消") { model.clearAllAsk = false }.prpButton(t, .ghost).accessibilityIdentifier("clearHealth.cancel")
                Button(armed ? "再点一次确认" : "清除") { if armed { Task { await model.clearAll() } } else { armed = true } }
                    .prpButton(t, .danger).accessibilityIdentifier("clearHealth.ok")
            }.padding(.top, 6)
        }
    }
}
