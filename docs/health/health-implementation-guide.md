# PRP Health — Implementation Guide for Claude Code

Nov 21, 2026 · @Jerry

## 交接说明

要开发的是 PRP 的 Health 模块：Train（训练计划与记录）、Diet（按天的餐食计划与记录）、Mine（动作库、训练 / 饮食历史、食物库、macro 目标），以及 Health 数据的导入和导出。技术栈由开发时决定，本文只规定数据、规则和验收标准。

交给 Claude Code 的文件（按优先级）：

| 文件 | 用途 | 当不一致时 |
| --- | --- | --- |
| PRP Health — Data Schema & Logic Spec（doc，导出成 Markdown） | 数据结构、展示和运行规则、导入导出 | **以它为准** |
| 本文 | 开发顺序、验收标准、测试用例 | 以 Spec 为准 |
| PRP\_UI\_Mock.html | 可运行的交互参考：页面结构、文案、交互顺序（mock 里过去 6 周的演示记录和「今天」的 3 个 demo 训练只为演示，正式 App 不要生成） | 仅作视觉和行为参考，代码不要照搬 |
| PRP\_library.json | prp\_library 示例：Week 1 的动作库 + 17 条食材 | 种子数据只用这两份 JSON，不用 Spec 里的旧示例 JSON；也用作测试数据 |
| PRP\_plan\_week1.json | prp\_plan 示例：11/23–11/29 的训练、餐食、每日 macro | 同上 |

重要：mock 里的 Finance、Home 小组件、情绪配色、视频存储等不在本次范围，见最后一节。

## 架构建议

把所有规则写成不依赖 UI 的纯函数，UI 只负责展示和调用；这样规则可以直接用下一节的测试用例验证。

| 层 | 内容 |
| --- | --- |
| **types** | Spec 里的全部 TypeScript 类型：ExerciseCategory、Exercise / Setting、SupersetExercise、TrainingSession、Workout、ActualRecord、Ingredient、Meal、MacroTarget / DailyMacroTarget、FrozenPrep / FrozenUsage、体重 |
| **storage** | 本地持久化（离线可用）。每类实体一张表 / 集合，主键是 `id`；建索引 `session.date`、`workout.sessionId`、`meal.(date, mealSession)`。带 schema 版本号和迁移机制 |
| **domain**（纯函数） | 设置摘要文案、预计时长、macro 计算、平均配速、状态转换、PR 更新、单位校验、日期范围、导入校验 / 差异 / 合并、导出组装 |
| **session runtime** | 进行中训练的状态（当前项、当前组 / 段、计时、暂停、休息倒计时、草稿）。每次操作后持久化，App 被杀掉后能 Resume |
| **UI** | Train / Diet / Mine 三个 tab 加训练全屏模式，以 mock 为准 |

约定：

- 重量存 kg、时长存秒、配速存 秒/公里；显示时换算（kg/lb，min/km、min/mi、km/h、mph）。
- macro 一律由食材库计算：kcal = P×4 + C×4 + F×9，不存计划里写的热量。
- 日期是本地 `YYYY-MM-DD`，时间戳是带时区的 ISO 字符串。
- 内部 id 与导入文件的 id 相同，导入是按 id 合并。

## 开发顺序与验收

按下面顺序做，每一步完成并通过验收再进入下一步。

1. **数据层 + 导入**
   - 实现类型、存储、迁移；实现 `prp_library` / `prp_plan` 的校验、差异、合并（Spec「导入」一节的 10 条）。
   - 验收：空库先导入 PRP\_plan\_week1.json → 拒绝并列出缺失 id；先导入 PRP\_library.json 再导入计划 → 11 次 session、43 个 workout、42 餐、7 天 macro 目标；第二次导入同一个库文件 → 新增 0、冲突 0。
2. **Train 页（只读）**
   - Today 卡片、日历（周一到周日；前后各 2 周的范围规则，范围外的日子灰色不可点）、Session 卡片（title / plannedStart / plannedMin）、Workout 卡片（设置摘要、区间、/侧、重量待定、超级组）。
   - 验收：11/25 显示 Yoga（07:20 · 45 min，9 项）和 Chest（16:30 · 60 min，3 项），文案与 mock 一致。
3. **训练运行**
   - Start / Exit / Resume / Finish；setsReps（kg / reps / RIR / ✓，重量待定必须先填）、超级组、timed（自动完成、组间休息、perSide 计时 ×2、−5s / +5s 区间内调整、↻ 重新计时）、run（一次 Start 连续计时、到时自动进下一段、预览后面的段、修改已计时段）；三类统一：自由翻页、计时器要按 Start、离开计时中的页先确认并作废、只有 Finish 才写记录（见 Spec「统一的训练流程」）。
   - Finish 弹窗：跳过项的原因（快捷原因）、跑步距离 / RPE / 心率、感受；PR test 变体更新 prKg。
   - 验收：下一节「训练」的全部用例。
4. **Diet**
   - 6 餐固定顺序、没有记录 = 「没有」+「＋ 安排」、Log / Undo / 不吃 / Edit（单位规则、适量）、当天目标、Prep 手动用量。
   - 验收：Week 1 每天计划合计与下一节「饮食」的数字完全一致。
5. **Mine**
   - 动作库（搜索、筛选、详情、新增变体、删除限制、手动改 PR、视频链接）、训练 / 饮食历史（近 6 周、日期筛选、状态标签、详情、删除记录）、食物库（食物 / 补剂、多标签）、目标（总设定 + 按周每日设定）。
6. **导出**
   - `prp_records` v4：sessions、workouts、meals（计划 + logged）、weights、macroTargets、refs。
   - 验收：导出的 JSON 里每个引用 id 都能在 refs 里找到；planned 和实际记录都在。

## 规则清单与测试用例

下面每一行都应该有对应的单元测试；数字来自 mock 实测。

### 训练

| 规则 | 输入 | 期望 |
| --- | --- | --- |
| Start | planned session | → inProgress，写 startedAt；同一时间只能有一个进行中 |
| Finish（部分完成） | 2 项，第 1 项完成 1 组，第 2 项 0 组，原因「Knee felt off」 | session done；第 1 项 done + actual；第 2 项 skipped + skipReason |
| Finish（一组都没做） | 任意 session | session 仍为 done，所有 workout skipped；inProgress 永远不回到 planned |
| 删除记录 | done session | → planned，清除时间 / 感受 / 心率 / RPE；workout → planned，删除 actual 和 skipReason |
| 重量待定 | weightKg = 0 且非 bodyweight，点 ✓ | 拒绝并提示「请先填写重量」 |
| PR | 普通变体实际 100 kg | prKg 不变 |
| PR | PR test 变体实际最大 50 kg，当前 prKg 45 | prKg = 50，提示「新 PR」 |
| 跑步分段 | 点 Next segment | 不弹框：记录本段实际时长并进入下一段，计时不停；段到时间自动进入下一段（记计划时长），最后一段继续计时直到点「结束这一段」 |
| 平均配速 | 完成段 300 s @ 420、1200 s @ 370、300 s @ 440（秒/公里）；跳过的段不计 | 按时长加权：Σsec ÷ Σ(sec ÷ pace) = 388 s/km |
| 跑步未到的段 | Finish 时还有没跑到的段 | 记为 `{ segmentIndex, skipped: true }` |
| 计时每侧 | timed 30 s，perSide | 计时目标 60 s；显示「2 × 30s/侧」 |
| 区间显示 | reps 12 / repsMax 15，rir 3 / rirMin 2 | 「3 × 12–15 · … · RIR 2–3」；实际每组只存一个数 |
| 跑步配速预填 | 段配速区间 5:30–6:00 /km | 配速框预填 6:00（较慢一端 paceMaxSec），用户可改 |
| 没计时的段 | 跑了第 1 段后提交，其余 8 段没计时 | Finish 弹窗提示「8 段没有计时 → 不记录」并列出段名；Save 后只存第 1 段，其余 skipped |
| 次数预填 | reps 12 / repsMax 15 | reps 框预填 15；标签旁显示 12–15 |
| 计时调整 | seconds 45 / secondsMin 30，当前目标 45 | +5s 禁用；−5s 到 30 后禁用；没有区间时 5 s–60 min |
| 重新计时 | 计时进行中点 ↻ | 本组已用时间归零，目标不变 |
| 超级组休息 | restBetweenRoundsSecMin 75 / Sec 90 | 显示「建议 1:15–1:30」，倒计时 90 s |
| Finish 提示（力量） | 3 组只打了第 1 组 | 「1/3 → done」+「2 组未完成 → 不记录：第 2 组、第 3 组」；actual 只有第 1 组 |
| Finish 提示（计时） | 2 组，第 1 组完成，第 2 组计时到 25 s 时点 Finish ✓ | 先弹「还在计时」；停止并提交后 Finish 弹窗提示「1 组未完成 → 不记录：第 2 组」；Save 后只存第 1 组 |
| 计时要按 Start | 进入计时动作或跑步页 | 计时不动，显示「▶ Start」 |
| Auto 关超时 | 目标 60 s，计时 70 s | 震动 + 提示音，显示红色 +0:10；点完成记 70 s |
| Auto 开 | 目标 5 min 到时 | 这一组 done，记 300 s；不翻页、不自动开始下一组 |
| 离开计时中的页 | 计时中点 Next / 另一组标签 / Finish / Exit | 弹「还在计时」；留在这里 → 继续；停止并离开 → 这一次计时作废，该组仍未完成 |
| 预览不算离开 | 跑步计时中点后面的段 | 只读预览，计时不停 |
| 力量没打勾 | 填了 60 kg × 8 没打勾，翻页再回来 | 数字还在；Finish 提示「1 组没有打勾 → 不记录」，Save 后不存 |
| 跑步有时间没配速 | 无计划配速的段计时 600 s，没填配速 | Finish 弹窗里可直接填；填 6:40 → 存 {600, 400}；不填 → skipped |
| Save & exit | 训练中退出再 Resume | 仍 inProgress，草稿都在，不写记录；当时的计时作废 |
| App 被关掉 | 计时中切到后台，之后 App 被关掉再打开 | 训练暂停在切后台那一刻，计时作废，提示「App 被关闭过，训练已暂停」；只切走不关则一切照常 |

### 饮食

| 规则 | 输入 | 期望 |
| --- | --- | --- |
| macro 计算 | Week 1 各天计划 | 周一 2,553 / 197.5 / 257.9 / 81.3；周二、周六 2,753 / 200.8 / 307.5 / 79.9；周三–周五 2,651 / 199.1 / 282.3 / 80.6；周日 2,549 / 200.6 / 257.2 / 79.8 |
| 适量 | qty = null | 显示「适量」，不计 macro |
| 单位 | 个 填 1.5；scoop 填 0.3 | 都拒绝；scoop 0.5 可以 |
| 单位换算 | cup / serving / 肌酸 5g；粒 | 1 scoop；1 个 |
| 标签 | 牛肉碎 80/20、鸡蛋、花生酱 | 蛋白质 + 脂肪；其他食材按热量占比最高自动判断 |
| 当天目标 | 11/23 | 2,550 / 200 / 257.5 / 80；没有每日设定的日子用总设定 2,650 / 200 / 282.5 / 80 |
| Log | Log 一餐 | 写 logged + loggedAt；**不**扣冷冻备餐 |
| 0 kcal 食物 | 蔬菜等 kcal = 0 | 不带标签，选择器归入「其他」 |
| g 数量 | qty 0 | 拒绝（必须 > 0，或留空 = 适量） |

### 日期范围

| 规则 | 输入 | 期望 |
| --- | --- | --- |
| 日历往后 | 任意 | 最多到今天 + 14 天 |
| 日历往前 | 最早记录在 3 天前 | 最早到那一天；记录超过 2 周时只到今天 − 14 天 |
| Mine 历史 | 任意 | 最多近 6 周；预设 7 天 / 2 周 / 4 周 / 6 周 / 自定义 |
| 周对齐 | 今天 11/21（周六） | 日历显示 11/16–11/22；翻到下一周为 11/23–11/29 |

### 导入

| 输入 | 期望 |
| --- | --- |
| 计划里引用不存在的动作 / 食材 | 拒绝，列出 `exercise:ex_unknown`、`ingredient:tofu` |
| 附带新食材 kcal 80，P 8 / C 2 / F 4.8 | 拒绝：「80 vs 83」 |
| 同上但 kcal 83.2 | 接受，预览「新增食材 1 · Tofu 豆腐」 |
| 计划里有 done 的 session 或 logged 的餐 | 拒绝 |
| 同 id 不同内容 | 标为冲突，默认保留 App，可勾选覆盖 |
| 覆盖日期 | 替换 planned session、未 Log 的餐、当天 macro 目标；保留 inProgress / done / logged |
| 计划里的 session id 与 App 内 done / inProgress 的 session 相同 | 拒绝整个文件，列出该 id（workout 同理） |
| 计划带 macroTarget | 预览显示 App → 文件对比和勾选框，默认不替换总设定 |
| 食材 unit.label 为「1 serving」 | 拒绝：label 只能是 100 g / 1 个 / 1 scoop |

## 不在本次范围 / 待定

- 冷冻备餐重新设计（生重 / 干重与熟重库存如何对应，是否与餐食联动）。本次按 mock 做手动用量即可。
- Clear（清空数据）的规则。
- 过去日期是否改为只显示有计划的日子。
- 跑步 PR、睡眠 / 疲劳 / 腰围记录（已定不做）。
- mock 里的 Finance、Home 小组件、情绪配色、Body 页、Mind / Connect。
- 本地视频上传（可先只支持 YouTube / URL 链接）。

## 给 Claude Code 的开场提示

把 Spec 和本文导出成 Markdown，和 PRP\_UI\_Mock.html、PRP\_library.json、PRP\_plan\_week1.json 一起放进仓库的 `docs/`，然后发：

```markdown
请按 docs/implementation-guide.md 开发 PRP Health 模块。
- 数据结构和规则以 docs/data-schema-spec.md 为准；docs/mocks/PRP_UI_Mock_v1_Base.html 是交互和文案参考，代码不要照搬。
- 先拿 docs/ 里的两个 JSON 做种子数据和测试数据。
- 按「开发顺序与验收」一步一步做；每一步先为「规则清单与测试用例」里对应的规则写单元测试，再实现，测试通过后告诉我再进入下一步。
- 遇到 Spec 没写清楚的地方先问我，不要自己假设。
- 开始前先告诉我你打算用的技术栈和目录结构。
```
