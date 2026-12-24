# PRP 计划 V2 导入契约与首次导入说明

核对日期：2026-11-19（Asia/Shanghai），已按“按日期导入/覆盖”更新。本说明基于当前已实现的 Swift 代码，不是拟议接口。交付文件位于同一目录：

- `prp_plan.v2.schema.json`：JSON Schema Draft 2020-12，`schema_version: 2` 的完整嵌套结构。
- `prp_plan.v2.first_import.example.json`：首次导入**测试示例**。所有名称带 `TEST ONLY` / `TEST`，营养来源标注为合成测试数据，**不是你的训练或饮食处方**。
- 本文件：Schema 无法表达的关系、数据库写入/保护规则、V1 兼容策略及实测记录。

V1 文件（`schema_version: 1`，`prp_plan.schema.json`）仍然可以导入，见第 6 节。

## 1. 实际入口与验证顺序

导入界面（Home → Health 方块 → Import 图标）是一个整页，分两步：第 1 步选择日期（接下来 7/14/30 天、全部日期或自定义），第 2 步选择文件（或“使用示例数据”）、查看预览和将被覆盖的日期，再点 Import；需要覆盖时弹出居中确认框。只调用 `PlanV2Service`，V1 与 V2 文件走同一入口：

1. `ExchangeCodec.decode`：大小/嵌套/数组/字符串限制，读取 `schema_version`。
2. `schema_version == 1`：先走完整的 V1 校验（`PlanService.validate`），再经 `PlanV2(v1:)` 显式转换；哈希使用 V1 原有规范化哈希。
3. `schema_version == 2`：解码为 `PlanV2`，然后把原始 JSON 与类型化重新编码结果逐层比较**键集合**：缺失字段、未知字段都拒绝；可空字段必须显式写 `null`。
4. `PlanV2.validate`：头部、范围、ID 唯一性、引用、每日覆盖、Dinner 替代项等业务校验（见第 4 节）。文件日期可以在过去。
5. `preview(content, selection:)`：实际导入日期 = 所选范围 ∩ 文件窗口（为空则拒绝）；检查版本冲突、是否已导入过；统计这些日期上**将被覆盖**的已有数据，并计算这些日期数据的**指纹**。
6. 点 Import 后 `apply(preview, confirmOverwrite:)`：用 preview 持有的**同一份原始字节**重新执行 1–4 步，确认哈希一致，再在 SQLite 事务内重算指纹，一致才写入；有已有数据时必须先在确认框选“覆盖并导入”。

App 不运行通用 JSON Schema 引擎。Schema 是代码规则中可用 JSON Schema 表达的部分；通过 Schema 不代表一定通过 App 的业务检查。

代码位置：

- `PRP/Domain/PlanV2.swift`：V2 类型、`validate`、V1 适配器、稳定 ID。
- `PRP/Application/PlanV2Service.swift`：校验、预览、指纹、事务化 Apply、导出。
- `PRP/Domain/SessionV2.swift`、`PRP/Application/SessionV2Service.swift`：Session 执行、实际记录、计时、日状态。
- `PRP/Application/DinnerChoiceService.swift`、`PRP/Data/Repositories/MealRepository.swift`：Dinner 选择、草稿、Log/Update/Undo、库存。
- `PRP/Data/PlanV2Migration.swift`：数据库 migration 7。

## 2. 首次导入的明确答案

| 问题 | 规则 |
|---|---|
| 谁生成 `plan_id`？ | 生成 JSON 的人或工具。App 不补填。必须能被 `UUID(uuidString:)` 解析。 |
| 首次 `revision` / `base_revision` | **1 / 0**，均为显式整数。 |
| 后续更新 | 沿用同一 `plan_id`，`base_revision = 当前版本`，`revision = 当前版本 + 1`。 |
| `schema_version` 与 `revision` 的关系 | 相互独立。`schema_version` 是文件格式（V2 固定为 2）；`revision` 是该计划内容的版本号。V1 计划的下一次修订可以用 V2 格式提交，只要 `plan_id`/`revision` 连续。 |
| 需要 `profile_id` 吗？ | 不需要，也不允许。 |
| 动作 ID | `strength.exercise_id`。同一语义动作在不同 Session/修订中保持同一 ID，Last/Max 依赖它。 |
| Session / 项目 ID | `sessions[].id` 在整个循环内唯一；`items[].id` 在同一 Session 内唯一。修订时**保持 Session ID 不变**才能被识别为同一 Session。 |

## 3. 结构、单位与空值

所有字段都必须出现（`required` + `additionalProperties:false`）。可空字段要显式写 `null`。

**头部**：`schema_version=2`，`type="prp_plan"`，`mode="replace_future_window"`，`units = {training_weight:"mg", food_quantity:"milli", nutrients:"decimal"}`，其余与 V1 相同。

**训练**：`training = {anchor_date, cycle_length, days:[{sessions:[...]}]}`。

- 一天 0–10 个 Session；**`sessions: []` 表示休息日**，不会生成任何训练记录。
- Session：`id`、`name`、`planned_start`（`HH:mm` 或 `null`）、`items`（1–50 个，有序）。
- 项目：`{id, phase, type, <type>: {...}}`，`phase` 为 `warmup`/`main`/`cooldown`，`type` 为判别字段，只能有与之同名的那一个负载对象：

| type | 字段 | 说明 |
|---|---|---|
| `strength` | `exercise_id, name, equipment, load_basis, sets[]` | 每组 `reps:{min,max}`、`weight`（mass 或 `null`）、`rir`（0–10 或 `null`）、`rest_seconds` |
| `cardio` | `name, duration_seconds:{min,max}, distance_meters, intensity, intervals` | `distance_meters`、`intervals` 可为 `null` |
| `yoga` | `name, duration_seconds:{min,max}, steps[]` | 每步 `name`、`seconds`（可 `null`） |
| `meditation` | `name, duration_seconds:{min,max}, method` | |

- **可选字段（2026-11-20 新增，可省略或写 `null`）**：Session `summary`（≤300，Train 卡片副标题）；cardio 与间歇阶段的 `target_pace_sec_per_km`（目标配速，秒/公里，60–1800）和 `cue`（≤200，提示语）；yoga 步骤的 `cue`。省略这些字段时内容哈希与之前相同；它们只出现在可选位置，写在其他对象上仍会被拒绝。

**执行页面**：每个力量项目一页；跑步按分段一页（有间歇时为 重复次数 × 阶段，否则整段一页）；每个瑜伽体式一页；冥想一页。只有最后一页显示 Finish。

**时间永远用秒，放在 `duration_seconds`/`seconds`，不要写进 `reps`。** 50–60 分钟 = `{"min":3000,"max":3600}`；固定时长写 `min == max`。
- 间歇：`intervals = {repeats, stages:[{name, seconds, intensity}]}`，阶段有序执行，总时长 = `repeats × Σ stages.seconds`。
- 推荐重量：`null` = 待定/未知（界面显示“待定”）；`{"milligrams":0}` = 明确零负重。两者不可互换。

**饮食**：`diet = {food_definitions, days:[...]}`，`days` 必须**逐日覆盖**整个窗口，每个日期恰好一次。

- 每日：`date`、`targets`（四项，每项数字或 `null`）、`meals`（1–10 个）。
- 餐次：`slot_id`、`title`、`time`、`items`、`alternatives`、`selected_alternative_id`。
- `items[].quantity` 可为 `null`，表示**份量未确认**；草稿可以保存，但不能 Log（App 拒绝“Confirm all quantities before logging”）。
- 数量单位必须等于 `food.basis.unit`（不做 g/ml/piece 换算）；`food.state`（raw/cooked/readyToEat）与营养基准一起由食材定义决定。
- 未知营养写 `null`，累计时传播未知，界面显示“— · 不完整”，不会当作 0。

## 4. Schema 之外的业务规则

### 头部与窗口
- 不再要求 `effective_from >= 今天`：日期由导入时的选择决定，过去的日期也可以导入（覆盖前会确认）。`effective_to >= effective_from`，最多 366 个自然日；所选范围同样最多 366 天。
- `exported_at` 需被 `ISO8601DateFormatter` 解析；`revision` 1–1,000,000 且 `revision == base_revision + 1`。

### 训练
- `cycle_length == days.count`，1–31。日期到循环日的映射：`index = ((日期 − anchor_date 的天数) mod cycle_length + cycle_length) mod cycle_length`。缺练不推迟循环。
- Session ID 在**整个循环**内唯一（同一处方需要在两天出现时，请分配两个 ID）；Session 内项目 ID 唯一；所有 ID 为 UUID。
- 文本：名称 1–100 字符；`equipment` ≤100；`intensity` ≤500；`method` ≤1000。
- 力量：1–20 组；`reps` 1–200 且 `min ≤ max`；`rest_seconds` 0–1800；重量 ≤1000 kg 或 `null`。
- 时长范围：1–86400 秒且 `min ≤ max`。距离 `null` 或 1–1,000,000 米。
- 间歇：`repeats` 1–100，阶段 1–100 个，每段 1–86400 秒；**总时长必须落在该项目 `duration_seconds` 范围内**。
- Yoga：1–100 步。已知步骤秒数之和不得超过 `duration_seconds.max`；若所有步骤都有秒数，其和还必须 ≥ `min`。只给总时长、步骤全为 `null` 是合法的，App **不会平均分配**未知时间。

### 饮食与 Dinner
- 每天必须有 `slot_id = "dinner"` 的餐次；`slot_id` 当天唯一；`time` 为 `HH:mm`（Dinner 还可以是 `FLEXIBLE`，见第 6 节）。
- 每日目标非 `null` 的值须为 0–10000。允许 `null`，此时该项 Dinner 额度和剩余额度显示为不完整。
- **替代选项只允许在 Dinner 上**；有替代选项时 Dinner 的 `items` 必须为空；最多 10 个选项，选项 ID 为 UUID 且唯一；`selected_alternative_id` 为 `null` 或引用其中一个选项。
- 每个列表最多 30 项、项 ID 唯一；每个 `items[].food` 必须与某个 `food_definitions` 元素完整值相等；`batch_ids` 必须为 `[]`（计划不能指定库存批次）。
- 食材定义 ≤500 个，ID 唯一。

### 四种营养数字的含义（App 计算，不写在文件中）
- **每日目标**：`targets`。
- **计划摄入**：当天全部草稿之和；Dinner 只计**当前选中**的选项，未选中的选项不计入计划、实际摄入或库存。
- **Dinner 计划额度**：目标 − 其他餐次（已 Log 的用实际值，未 Log 的用草稿值）。
- **实际剩余额度**：目标 − 当天所有已 Log 的实际摄入（含 Dinner）。
- 任一相关营养未知，结果即为未知并标记不完整；不会生成看似精确的余量。

## 5. 按日期导入、覆盖与版本

**导入哪些日期**：只导入“所选日期范围 ∩ 文件 `effective_from..effective_to`”。范围外的日期，以及所选范围内但文件没有覆盖的日期，都不会改动。交集为空时拒绝导入。

**覆盖**：实际导入的每个日期，如果 App 里已有任何训练或饮食数据，Import 前会弹出确认框，列出将被覆盖的数量（训练安排、已开始/完成的训练、餐次和已 Log 的餐次、营养目标）。选择“覆盖并导入”后，在一个事务里对每个日期：

1. 删除该日期的全部训练数据：V2 训练安排和训练记录（包括已完成的，及其处方快照和实际记录）、V1 旧版训练安排和训练记录。
2. 删除该日期的全部饮食数据：营养目标、餐次草稿（包括你改过的和 Dinner 选择）、全部摄入记录（包括已撤销的历史）。这些摄入从库存批次扣减的数量随之恢复：扣减和撤销流水一起删除，批次余量回到 Log 之前。
3. 按文件重新写入该日期的训练安排、营养目标、餐次和 Dinner 选项。

不受影响：体重、心情、库存批次本身、Grocery、PIN 和设置，以及所选日期之外的所有数据。已有数据为空的日期不需要确认。

**版本规则**（与之前相同，只是不再“重复即跳过”）：

- 同 `plan_id + revision` 已存在且哈希相同 → 复用已存版本，按所选日期重新写入（可以把同一份文件导入到不同日期，或者重新导入覆盖）。哈希不同 → 拒绝。哈希 = 清空 `exported_at`/`app_version` 后的类型化、键排序 JSON 的 SHA-256。
- 新 revision 必须满足 `base_revision == 当前版本`，否则“Stale base revision”。重新导入较旧但已存在的 revision 允许，`current_revision` 不会降低。
- Preview 之后这些日期的数据发生任何变化，指纹不一致，Import 拒绝，需要重新选择文件。
- 写入在一个事务中完成，失败全部回滚。

内部 Session 记录 ID = 由 `profile:日期:session.id` 派生的稳定 UUID；同一文件重复导入不会产生重复 Session。已开始的 Session 在数据库中仍然不可修改（触发器禁止修改处方快照），只有确认覆盖才会整条删除。

**Clear**（两级，确认框内勾选）：默认只清除导入的数据——计划、未开始的训练安排、休息日标记、营养目标、未 Log 的餐次草稿和采购清单；已开始/完成的训练、已 Log 的餐、库存、食材目录和体重保留。勾选“同时清除本地记录”后清除全部训练、饮食数据和体重，以及 Mine 中的动作库、自定义食物、常用餐和晚餐偏好。导入计划时会把其中的动作、体式、跑步和冥想自动加入动作库（已删除的不会被重新加入）。两种情况都保留心情、PIN 和设置，并在清除前自动保存 SQLite 快照（`pre-clear-*.sqlite`）。仅用于开发测试。

## 6. V1 兼容策略

V1 文件经 `PlanV2(v1:)` 转换后按上述规则写入：

- 每个 V1 训练日的动作列表 → **一个** Session（`name = title`，`planned_start = null`，全部 `phase = main`）；空动作列表 → 休息日。
- V1 每组 `reps: n` → `{min:n, max:n}`；**V1 已知重量原样保留**（含 0），不被解释为未知；`rir = null`。
- V1 公共目标和四个餐模板展开到窗口内每个日期，并追加空的 Dinner（`time = "FLEXIBLE"`，与 V1 行为一致，不编造时间）。
- 转换产生的 Session/项目 ID 由 `plan_id` + 循环日序号派生，稳定可复现；同一文件多次导入不会产生重复 Session。
- 哈希使用 V1 原有规范化哈希，因此已经用旧版本导入过的 V1 文件再次导入会被识别为重复。

## 7. 示例的适用日期

示例窗口 **2026-11-20 至 2026-11-26**，时区 Asia/Shanghai，`anchor_date = 2026-11-20`，3 天循环：

| 循环日 | Session |
|---|---|
| 1 | `07:00` 晨跑（cardio，50–60 分钟，距离未知）；`16:00` 混合（yoga 仅总时长 → strength 8–12 次、首组重量待定 RIR 3、次组明确 0 kg → 间歇 3×(180 s + 120 s) → meditation） |
| 2 | 恢复（yoga + meditation，无计划开始时间） |
| 3 | 休息日 |

饮食：每日目标不同（2000–2600 kcal）；早餐份量隔日交替（1 / 2 份）；2026-11-21 午餐份量与营养均未知；隔日 Dinner 有两个替代选项并预选 A，其余日期 Dinner 为空草稿。

导入时选择的范围需要和 2026-11-20 至 11-26 有交集，过去的日期也可以导入。想把示例用在其他日期，用 `python3 scripts/generate_v2_contracts.py YYYY-MM-DD` 以指定开始日重新生成（同时会重写 Schema，内容不变）。测试通过注入时钟固定在示例开始日，因此可重复运行。

示例 SHA-256：`83ea15fd6d6e5a1e61dfe9a2c80cb78e9ce616141a8e81c66c79ff196234a9ee`。

## 8. 测试方法与结果

测试使用 XCTest、真实的 `PlanV2Service` / `SessionV2Service` / `MealService` / `BackupService` / `ReportService` 和完整 migrations。数据库位于测试进程临时目录中的随机 UUID 路径，运行在单独的 `PRP-Import-Contract-Verification` 模拟器上。没有另写宽松解析器，也没有连接或修改用户手机/已有模拟器数据库。

`PRPTests/PlanV2Tests.swift`（9 项）覆盖：null 与零重量的保存/读取/导出一致；次数/时长范围与非法范围；未知字段、重复 Session ID、缺日期、无效 Dinner 选择被拒绝；两个 Session 独立开始/完成、同时只允许一个运行；混合类型导航、计时、退出与恢复、仅最后一页可 Finish、Finish 不自动完成未填项；间歇顺序/轮次/总时长；Yoga 仅总时长；每日目标与草稿独立；Dinner 仅计所选项且其他餐变化不覆盖；未知营养不完整；Log/Update/Undo 幂等且不重复扣库存；V1 适配、哈希、重复、稳定 ID；按日期导入只写交集日期、过去文件可导入、空交集/倒序范围拒绝；覆盖必须确认、确认后删除已完成训练和已 Log 餐食并恢复库存、范围外数据和体重不变、覆盖后完整备份仍通过校验；修订冲突、过期预览、旧 revision 可重新导入；Clear 只清训练/饮食并保留体重/心情/profile、清除前快照；任意天数报告；V2 周报与备份/恢复/替换失败回滚；schema 6 → 7 升级与失败 migration 回滚。

`PRPUITests/LaunchTests.testImportByDatesOverwriteConfirmationAndClear` 验证两页导入、再次导入时的覆盖确认、Mind/Finance/Connect 按钮不可用和 Clear 确认。`testV2MultipleSessionsMixedNavigationExitResumeRelaunchAndFinish` 在模拟器上通过真实导入路径安装示例，验证：同日两个 Session 的 Start/Resume/Finished、全屏隐藏 Tab、无 Pause、仅最后一页显示 Finish、确认退出后可恢复、后台/重启后回到原页面、日状态 0/2 → 1/2 → 2/2 以及 Home 显示。

复现命令：

```sh
python3 scripts/validate_contracts.py
xcodebuild -project PRP.xcodeproj -scheme PRP -destination 'platform=iOS Simulator,id=1B0745DC-83EC-4F2B-A54D-34F1CE79DA63' -derivedDataPath .build-contract -parallel-testing-enabled NO test
```

实际结果见 `IMPLEMENTATION_STATUS.md`。
