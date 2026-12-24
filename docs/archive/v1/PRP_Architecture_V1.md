# PRP Architecture Design — V1

版本：1.0 · 2026-11-16 · 状态：待实现的架构基线

## 1. 架构结论

采用 **SwiftUI 原生 iOS App + 本地 SQLite + JSON 文件交换 + ChatGPT Plus 外部规划**。

App 是日常执行与记录入口；SQLite 是本机业务数据的唯一权威来源；ChatGPT 负责建议和计划，不直接访问或修改数据库。第一版不部署后端，不使用模型 API，不建立云端账号。本文是正式 App 的设计，不代表现有 HTML 原型已经具备这些能力。

| 已确定 | V1 方案 |
|---|---|
| 使用者 | 一位个人用户、一台 iPhone 为主 |
| 界面 | 已确认的 PRP Mock；原生重建，不用 WebView 包装 |
| 导航 | 四位本地密码 → Home / Train / Diet / Body |
| 数据库 | SQLite，本机持久化 |
| AI | 共用现有 ChatGPT Plus，训练与饮食分别配置指导规则 |
| AI 交换 | 手动导出报告、导入计划 JSON；一次文件操作，不逐条录入 |
| 安装 | Mac / Xcode，同一开发者身份与 Bundle ID，覆盖更新 |
| 成本目标 | 无额外模型 API 费，无服务器或数据库月费 |
| 后续扩展 | Finance、Mind、Connect、家庭成员与共享资源 |

## 2. 系统总览

```mermaid
flowchart TD
    UI["SwiftUI 页面"] --> VM["页面状态与操作"]
    VM --> DOMAIN["业务服务"]
    DOMAIN --> REPO["Repository"]
    REPO --> DB[("本地 SQLite")]
    DOMAIN --> EXCHANGE["JSON 导入导出"]
    EXCHANGE <--> FILES["Files 文件"]
    FILES --> AI["ChatGPT：分析与规划"]
    AI --> FILES
    DOMAIN --> APPLE["原生适配器"]
    APPLE --> NOTICE["提醒与后续日历集成"]
```

网络只发生在用户使用 ChatGPT、选择云端 Files 位置等外部操作时。打开计划、记录训练、计算营养、保存体重和本地备份均不依赖模型或服务器。

## 3. 分层与依赖方向

| 层 | 组件 | 职责 |
|---|---|---|
| Presentation | SwiftUI Views、ViewModels、AppRouter | 显示数据、输入校验提示、页面切换、确认框 |
| Application | TrainingService、MealService、InventoryService、PlanService、ReportService、BackupService | 组织用例，定义跨表事务边界 |
| Domain | Session、MealDraft、Intake、PlanVersion、Nutrition、UnitConversion | 状态规则、计算、不可覆盖历史的约束 |
| Data | Repositories、DatabaseStore、MigrationRunner | 参数化 SQL、事务、查询、迁移 |
| Platform | FileExchange、NotificationAdapter、PasscodeStore、后续 CalendarAdapter | 对接系统能力 |

依赖单向向下；页面不能直接执行 SQL。所有写操作通过业务服务。业务计算尽量用纯 Swift，便于独立测试。ViewModel 在主线程更新 UI，数据库由独立的串行 actor 管理。

第一版使用系统 SQLite3 接口，封装少量通用能力：打开连接、绑定参数、执行查询、事务、迁移、备份。避免自行建立复杂 ORM。连接不跨 actor 随意传递；禁止把用户文本拼接进 SQL。

## 4. 页面与导航

```mermaid
flowchart TD
    LOCK["PRP · 四位密码"] --> HOME["Home"]
    HOME --> TRAIN["Train 总览"]
    HOME --> DIET["Diet"]
    HOME --> BODY["Body"]
    TRAIN --> SESSION["全屏 Session"]
    SESSION --> EXIT{"退出确认"}
    EXIT -->|保留记录| TRAIN
    EXIT -->|继续| SESSION
    SESSION --> LAST["最后一个动作页"]
    LAST --> FINISH["Finish · 保存"]
    FINISH --> TRAIN
```

- Home：中文心情选择、四个模块方块；Health 下展示训练摘要；Import / Export 在 Health 上方。
- Train：今日 Session 卡片、横向日期选择、所选日期训练摘要。完成后卡片变色并显示 Finished，不再显示 Start。
- Diet：Meals / Prep；餐食草稿、实际摄入、单一 Dinner 余量与建议、备餐库存。
- Body：体重折线图；横轴日期，纵轴 kg 刻度；按日期列出历史。
- Home、Train 总览、Diet、Body 始终显示四个 Tab。
- Session 是独立全屏路由：不显示 Tab；一动作一页；没有 Pause；仅最后一个动作页提供 Finish。
- 从 Session 返回、系统返回手势都进入退出确认；强制终止无法弹确认，依靠已持久化记录恢复。
- 心情按日期保存，改变整套颜色令牌；配色不影响完成状态的文字与勾选标识。

## 5. SQLite 部署与连接

数据库位置：通过 FileManager 获取 App 的 Application Support 目录，再创建 `PRP/prp.sqlite`。不要硬编码 iOS 沙盒的绝对路径，也不要放入 App bundle、Caches 或临时目录。[1]

建议配置：

```sql
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;
PRAGMA synchronous = FULL;
PRAGMA busy_timeout = 5000;
```

每次打开连接都启用并确认外键；WAL 及其他配置检查返回值。WAL 可能产生 `-wal`、`-shm` 文件，不能仅复制正在使用中的主文件作为备份。[2][3]

- 单一 DatabaseStore actor 串行管理读写；V1 无需连接池。
- 事务成功提交后再通知 UI 成功；写入失败保留页面输入，并允许重试。
- 对日期、关联 ID、状态建立必要索引；不为每个字段建立索引。
- 数据库打开失败时进入恢复页面，不自动删除数据库重新初始化。
- `CHECK`、`NOT NULL`、`UNIQUE`、外键约束与服务层校验并用。

## 6. 数据模型

### 6.1 通用约定

- 主键：本地生成 UUID TEXT；业务 ID 稳定，不使用显示名称当身份。
- 时间点：UTC epoch 毫秒 INTEGER；业务日期：`YYYY-MM-DD` TEXT，并保存事件发生时的时区。
- 设置中保存计划时区；旅行或跨午夜不自动改写既有记录所属日期。
- 重量、食材数量采用明确的整数最小单位；训练重量统一存毫克或其他明确高精度整数单位，界面转换 kg / lb。不得把四舍五入后的展示值来回写回。
- 食材数量：`quantity_milli` + `quantity_unit`（g / ml / piece），支持半个鸡蛋等分量。
- 营养：明确基准数量、单位、食物生熟状态及数据来源；未知值为 null，不当作 0。
- 已记录的动作与营养数据保存快照，目录后续修改不改变历史。
- 常规业务表携带 `created_at` / `updated_at`；需要归属的记录关联 `profile_id`，V1 只有一个 profile。

### 6.2 表分组

| 分组 | 表 | 主要字段与用途 |
|---|---|---|
| 个人 | profiles | id、目标、时区、偏好；无需云端登录 |
| 设置 | app_settings | 单位、锁定策略、最近成功备份时间 |
| 心情 | mood_entries | profile_id、local_date、mood；同一天唯一 |
| 食材目录 | foods | id、名称、品牌、生/熟、基准数量/单位、kcal/P/C/F、来源与版本 |
| 动作目录 | exercises | id、名称、器械、计量类型、重量口径（单手/总重量） |
| 计划 | plans | id、模块、当前 revision、有效区间、cycle_length |
| 计划版本 | plan_versions | plan_id、revision、payload_hash、来源、完整规范化计划快照 |
| 训练模板 | workout_templates | version_id、cycle_day、标题、时长、休息/训练类型 |
| 模板动作 | workout_template_exercises | template_id、exercise_id、顺序 |
| 目标组 | workout_target_sets | template_exercise_id、set_index、目标次数、标准重量、休息秒数 |
| 日程实例 | scheduled_workouts | profile_id、local_date、slot_id、template_id、status、source_revision |
| 实际训练 | workout_sessions | scheduled_workout_id、状态、开始/结束时间、elapsed_ms、当前动作位置 |
| 训练计时段 | session_segments | session_id、started_at、ended_at；支持退出再继续 |
| Session 动作 | session_exercises | session_id、exercise_id、顺序、名称/目标快照 |
| 实际组 | workout_sets | session_exercise_id、组序号、目标快照、actual_weight、actual_reps、status、completed_at |
| 餐食模板 | meal_templates / meal_template_items | version_id、餐位、时间、食材与计划分量 |
| 营养目标 | daily_nutrition_targets | profile_id、local_date、kcal/P/C/F、来源版本；开始记录后保留日期快照 |
| 每日餐位 | daily_meals | profile_id、local_date、slot_id、名称、来源版本、draft_revision |
| 餐食草稿 | meal_draft_items | daily_meal_id、food_id、数量/单位、营养引用 |
| 实际摄入 | meal_intakes / intake_items | daily_meal_id、revision、状态、食材分量和营养快照 |
| 备餐批次 | prep_batches | food_id、完成日期、实际产出、计量单位、营养快照、可选保存期限 |
| 库存流水 | inventory_movements | batch_id、signed_quantity、reason、intake_item_id、operation_id、reverses_id |
| 购物 | shopping_items | food_id 或自由名称、数量/单位、来源计划、勾选状态、是否手动项 |
| 体重 | body_weight_entries | profile_id、local_date、weight、source；V1 每天一个值 |
| 文件操作 | import_jobs / export_jobs | 文件类型、hash、版本、预览/执行结果、错误、时间 |
| 迁移 | schema_migrations | 版本、校验和、执行时间 |

`plan_versions` 中 JSON 保存完整版本和来源，不替代可查询的业务表。计划中的营养目标与食物来源会进入对应日期/实际记录快照。

### 6.3 核心关系

```mermaid
erDiagram
    PLAN_VERSION ||--o{ WORKOUT_TEMPLATE : defines
    WORKOUT_TEMPLATE ||--o{ SCHEDULED_WORKOUT : schedules
    SCHEDULED_WORKOUT ||--o| WORKOUT_SESSION : executes
    WORKOUT_SESSION ||--|{ SESSION_EXERCISE : contains
    SESSION_EXERCISE ||--o{ WORKOUT_SET : records
```

```mermaid
erDiagram
    DAILY_MEAL ||--o{ DRAFT_ITEM : drafts
    DAILY_MEAL ||--o{ MEAL_INTAKE : revisions
    MEAL_INTAKE ||--|{ INTAKE_ITEM : contains
    INTAKE_ITEM ||--o{ INVENTORY_MOVEMENT : allocates
    PREP_BATCH ||--o{ INVENTORY_MOVEMENT : changes
```

### 6.4 关键约束

- 唯一 `(profile_id, local_date, slot_id)` 训练日程与餐位，支持以后同一天多个时段。
- 一个 scheduled_workout 在 V1 至多一个 session；退出继续复用它，Finished 后不重复创建。
- 一个 profile 最多一个未完成 session（active / suspended）。
- 唯一 `(session_exercise_id, set_index)`，防止重复组记录。
- 同一餐位只允许一个有效实际摄入版本；旧版本标记 superseded，不静默删除。
- `operation_id` 唯一，确保双击 Log / Undo / Import 不重复扣库存或创建记录。
- 目录项被历史引用时只归档，不物理删除。

## 7. 训练领域规则

### 7.1 计划循环

V1 使用日期驱动循环：`anchor_date + cycle_length + cycle_day`。支持七天和自定义 N 天；休息日也是周期的一部分。生成未来有限窗口的日期实例，用稳定 slot_id 去重。

错过某天不自动把整周顺延。根据完成进度滚动的循环方式作为后续扩展；AI 也可以明确输出下一阶段的日期安排。

### 7.2 Session 生命周期

```mermaid
stateDiagram-v2
    [*] --> Planned
    Planned --> Active: Start
    Active --> Suspended: 确认退出
    Suspended --> Active: Resume
    Active --> Finished: 最后动作页 Finish
    Finished --> [*]
```

Suspended 是退出后的内部状态，不提供 Pause 按钮。用户按 Home 键、锁屏或切到其他 App 不等于主动退出，Session 继续按时间点计算总时长。

- Start：在一个事务中建立 Session、动作与目标组快照、计时段。
- 每组编辑和勾选立即保存；完成一组时保存休息截止时间。
- 切换动作只修改当前页索引，不重置总计时。
- 确认退出：结束当前计时段，保留记录和动作位置；返回 Train。
- Finish 仅最后动作页可触发，服务层也校验。允许有未完成组，保留它们为 skipped/incomplete，不冒充完成。
- Finish 事务：关闭计时段、记录结束、标记日程 Finished；提交后更新总览卡片。
- 页面离开前先落盘当前输入，避免键盘尚未收起时丢值。

### 7.3 计时与恢复

显示定时器仅用于刷新 UI，不作为真实时间来源。用持久化开始时间、累计时长和截止时间恢复状态；前台可用单调时钟计算区间，跨进程恢复用保存的时间点。检测到异常时钟跳变或异常长中断时提示确认时长，不静默产生负数或夸大的时长。

崩溃或系统终止后找到未完成 session，恢复组记录、页索引和计时状态。对非正常终止后的不明确时长允许在恢复页确认；不增加常规训练暂停按钮。

### 7.4 Last、PR、单位

- Last：相同 exercise_id + 器械/重量口径的上一次已结束 Session 的有效实际组。
- PR：历史有效已完成组中的最大标准重量，附次数和日期；不把 AI 推荐重量当历史纪录。
- 单手哑铃重量与双手总重量不能直接比较；动作目录明确口径。
- 内部保留统一标准单位；`lb = kg × 2.20462262185`。切换只改显示，不修改存储值。
- 用户在 lb 模式实际编辑后才转回标准单位存储；次数不转换。
- 没有历史时显示「—」，不使用 Mock 的示例历史填充真实记录。

## 8. 饮食：计划、草稿、实际

三层严格分开：餐模板 → 当天可编辑草稿 → 用户确认的实际摄入。

| 操作 | 草稿 | 已摄入 | 库存 |
|---|---|---|---|
| 修改鸡蛋 2→3 | 更新 | 不变 | 不变 |
| Save draft | 保存草稿 | 不变 | 不变 |
| Log | 保留草稿 | 新增实际快照 | 按实际批次扣减 |
| Edit 已记录餐后 Save draft | 保存另一份草稿 | 原值不变 | 不变 |
| Update log | 同步新草稿 | 新版本替代旧版本 | 事务内撤销旧扣减、应用新扣减 |
| Undo | 保留可编辑草稿 | 撤销有效实际版本 | 反向流水恢复原批次 |

每餐的食材数量、单位、营养快照独立保存。记录部分实际进食可以通过修改分量实现；不把「有计划」视作「已吃」。营养不完整时显示覆盖情况和未知项，不给出看似精确的缺口。

### 8.1 Dinner 动态余量

对 kcal / protein / carbs / fat 分别计算：

`晚餐预算 = 当天目标 − 前四餐合计（已记录餐取实际，否则取草稿）`

`当天实际剩余 = 当天目标 − 所有已确认摄入（包括已记录晚餐）`

两者不能混淆。Dinner 区展示第一种及「已预留草稿」提示；已记录晚餐后额外显示当天实际差额，避免用户误以为还需再吃一顿。负数显示超额，不截断掩盖。

建议分量由本地规则计算，不调用 LLM：优先选择可用食材，按目标大致分配，再按合理分量取整；标记为估计，不承诺精确满足全部宏量目标。V1 不求解复杂营养优化。

未编辑的自动建议随前四餐变化更新；用户保存的晚餐草稿不被自动覆盖，只提示余量变化并允许重新生成。已记录晚餐只通过明确编辑更新。

## 9. Meal Prep 与库存

原材料与熟食分开。第一版以熟食批次库存为核心，购物原材料支持手动修正；不根据模型猜测的生熟比例扣减库存。

- 备餐录入实际产出克数，建立新批次与入库流水。
- 同种食物有多个批次时，建议先用较早到期的批次，允许改选。
- 一份 intake_item 可以从多个批次分配；每项分配各一条流水。
- 可用量 = 对该批次有效流水求和；缓存量只能由同一事务同步维护，不能成为另一份独立事实。
- 扣减前校验批次、熟重单位与余量，禁止默默扣成负数。
- 库存不足：提示补录批次、修改数量，或明确选择外食/非库存来源；不把饮食记录强行全部绑定库存。
- 丢弃、分享等属于库存消耗，不计入个人营养。
- Undo 必须恢复原来扣减的批次，不把数量随意加到最新批次。
- 购物汇总只有单位兼容时合并；不能把 ml、g、个直接相加。
- 批次营养可由原材料配方总营养 / 实际熟食产出计算，或使用匹配熟态食材参考；不可两种口径混算。

记录摄入、保存营养快照、分配库存、写入流水必须在同一 SQLite 事务内成功或全部回滚。

## 10. 体重、日期与主题

- 每条体重包含 local_date、标准重量、source；V1 每天一条，重复日期明确更新。
- X 轴按真实日期间隔绘制，Y 轴根据数据范围给出有单位刻度；缺少日期不插入假的体重。
- History 展示对应日期和数值。示例数据仅存在预览/测试模式，正式数据库首次启动为空。
- 心情保存到 mood_entries，颜色来自 ThemeTokens；不把情绪输入作为医学判断。
- 主题统一定义背景、卡片、文字、强调色、完成色和边框；完成状态同时使用 ✓ / Finished，避免只靠颜色表达。

## 11. JSON 交换协议

使用三个明确文件类型；所有文件包含 schema_version、type、exported_at、app_version，未知主版本拒绝处理。

| 类型 | 方向 | 包含内容 | 绝不做什么 |
|---|---|---|---|
| prp_plan | ChatGPT → App | 训练、饮食、目标、食材引用、版本与有效日期 | 不直接写实际训练、体重或库存余额 |
| prp_week_report | App → ChatGPT | 偏好、选定日期范围、真实执行、覆盖率、当前计划和库存快照 | 不把没记录当 0，不含密码 |
| prp_backup | App → Files → App | 完整业务数据库的逻辑快照与版本清单 | 不作为计划导入，不直接与模型交换 |

### 11.1 计划头部与示例形状

下例仅演示协议形状，不是完整可导入计划：

```json
{
  "schema_version": 1,
  "type": "prp_plan",
  "plan_id": "uuid-of-stable-plan",
  "revision": 2,
  "base_revision": 1,
  "effective_from": "2026-11-23",
  "timezone": "Asia/Singapore",
  "mode": "replace_future_window",
  "units": {"training_weight": "kg"},
  "training": {
    "anchor_date": "2026-11-23",
    "cycle_length": 7,
    "days": []
  },
  "diet": {"targets": {}, "meal_templates": [], "food_definitions": []}
}
```

完整 JSON Schema 与可导入示例在实现阶段定义。每个动作、餐位、食材都有稳定 ID；模型沿用报告提供的 ID。新 ID 在预览中标为新增，禁止只靠相似名称自动合并。

食材可以引用现有 food_id；新增食材必须携带单位、生熟状态、营养基准、来源与是否估计，由用户确认后纳入目录。目录更新不回溯修改已有摄入快照。

### 11.2 导入管道

```mermaid
flowchart TD
    FILE["选择 JSON"] --> CHECK["大小、类型、字段校验"]
    CHECK --> RULES["日期、单位、ID、版本校验"]
    RULES --> PREVIEW["变更预览"]
    PREVIEW --> APPLY{"用户 Apply"}
    APPLY -->|确认| TX["事务写入新版本"]
    APPLY -->|取消| END["不修改数据"]
    TX --> DB[("SQLite")]
```

- 建议第一版计划文件上限 2 MB；对天数、动作数、组数、嵌套深度和字符串长度设上限。
- 不接受非有限数、负重量、无效日期、未知单位、不完整必填字段或悬空 ID。
- hash 相同且已导入：直接提示已应用。相同 plan_id/revision 不同 hash：冲突，拒绝覆盖。
- base_revision 不匹配：展示版本冲突，不自动以旧计划覆盖新计划。
- 仅替换声明的未来时间窗口；范围外不变。
- 已开始/完成 Session 保留原快照；已确认餐食、体重、库存不受影响。
- 今天未确认的餐食草稿可列为变更项，由用户确认；用户手动编辑项明确提示冲突。
- 预览内容与应用内容必须来自同一已校验对象；整个导入只提交一次事务。
- 使用 SwiftUI 文件选择器与系统授权的 URL 读取文件；正确结束临时文件访问权限。[4]

### 11.3 周报输出

默认输出今天及之前六个本地日期，可选择完整上一周。报告包含范围与时区：

1. 个人目标、器械、饮食偏好与限制；可选排除个人信息。
2. 当前计划 ID/revision、实际训练组、Session 时长、跳过项目。
3. 体重日期序列；各天饮食实际与草稿分开。
4. 完成/未记录/未知状态及覆盖率，不能把遗漏解释为没有吃或没有练。
5. 食材库存为导出时点快照，不冒充每一天的历史库存。
6. 简短统计、食物参考来源、单位说明及下一版计划 Schema。
7. 分别提供训练专家、饮食专家提示词，要求返回一个协调一致的 plan 文件。

从数据库一致性读快照生成报告。可以保留导出日志和文件 hash；重新导出不会修改业务数据。

## 12. 本地业务接口

这些是 Swift 服务方法，不是 HTTP API；第一版没有服务器端 endpoints。

| 服务 | 代表性操作 |
|---|---|
| PlanService | validateImport、previewChanges、applyPlan、materializeDates |
| TrainingService | startSession、updateSet、completeSet、exitSession、resumeSession、finishSession、getLastAndPR |
| MealService | saveDraft、logMeal、updateLoggedMeal、undoMeal、calculateDinnerBudget |
| InventoryService | addBatch、allocate、consume、reverse、getAvailable |
| BodyService | upsertWeight、listWeights |
| ReportService | buildWeekReport、exportTemplate |
| BackupService | exportFullBackup、validateRestore、restoreBackup |
| ThemeService | saveMood、resolveTheme |

跨领域用例由 Application 层统筹。例如 MealService 调用同一事务下的库存仓库，不能先独立扣库存，再另开事务写进食记录。

## 13. 备份、恢复与 App 更新

### 13.1 两种备份

- **用户完整备份**：`prp_backup` JSON，含所有业务表、ID、版本、数量单位及关联；不含密码凭据。由 Files 导出到用户选择的位置，包括可选 iCloud Drive。
- **迁移前内部快照**：用 SQLite Backup API 创建一致性的 `.sqlite` 文件；不用直接复制活跃主文件。[5]

内部备份也在 App 沙盒里，删除 App 时可能一起消失，因此不能替代用户导出到沙盒外的备份。文件保存到 iCloud Drive 不等于 SQLite 跨设备同步。

### 13.2 恢复流程

选择备份 → 检查类型/版本/大小/关联/校验和 → 在临时数据库恢复 → 完整性与外键检查 → 展示日期范围和数量 → 用户确认替换 → 关闭现有连接 → 用受控替换流程切换数据库 → 重开并校验。

保留旧库回滚点；失败时不留下半恢复状态。恢复不是把旧文件直接覆盖正在使用的数据库。未来数据库版本不支持则拒绝，不能静默删字段。

### 13.3 更新与迁移

四种版本分别管理：App build、DB schema、JSON schema、plan revision。

1. 继续使用稳定 Bundle ID 和同一开发身份覆盖安装，不常规卸载 App。
2. 首次启动新 build 时检查 DB schema。
3. 若需升级，先创建内部一致性快照，依次执行 migrations。
4. 每个迁移检查行数、关联和关键数据；失败回滚并提供恢复入口。
5. migration 成功前不进入可写业务界面；禁止“失败后清空重新建库”。

每次发布前实际测试旧版本数据库升级，以及免费签名重新安装后记录仍在。数据库路径运行时解析，安装目录变化不影响数据定位。

## 14. 本地密码与权限

- 四位密码只是本地入口锁，不建立服务端登录或验证码流程。
- HTML 的 1234 是演示值；正式 App 由用户预设，凭据放 Keychain，不写进源码、数据库或导出文件。
- 不宣称四位密码为数据库加密；数据主要依赖 iOS 沙盒与系统文件保护。密码可使用带盐派生校验值保存。
- V1 不加入生物识别、云账号或复杂验证。忘记密码的本机恢复流程需在实现前确定，不能通过删除数据库来“找回”。
- 文件选择权限按次使用；通知权限只在启用休息提醒时请求；日历功能未启用不请求日历权限。
- 默认无遥测上传，无模型请求，无自动上传健康或饮食记录。

## 15. Apple 生态适配

| 能力 | V1 | 后续 |
|---|---|---|
| Files | 计划导入、报告/备份导出 | 更便利的分享入口 |
| 本地通知 | 可选休息截止提醒；拒绝权限不影响计时 | 提醒策略调整 |
| Calendar | 不阻塞核心开发；可选日历文件导出 | 授权后的原生日历写入、事件 ID 去重 |
| Reminders / Notes | 暂不直接集成 | 独立适配，按各自实际能力实现 |
| Apple Watch / Health | 暂不包含 | 独立评估权限、数据口径和设备同步 |

后台不依赖持续运行的秒级定时器；休息提醒用截止时间和系统通知，返回前台重新计算。通知是否被静音或系统延迟不改变记录事实。

## 16. 推荐代码组织

```text
PRP/
  App/                 # 启动、依赖装配、路由、入口锁
  DesignSystem/        # 色彩、字体、卡片、心情主题
  Features/
    Home/
    Training/
    Diet/
    Body/
    Exchange/
  Domain/              # 模型、状态、营养与单位计算
  Application/         # 用例服务、事务协调
  Data/
    SQLite/            # DatabaseStore、绑定、查询
    Repositories/
    Migrations/
  Platform/            # Files、Keychain、Notifications
  Contracts/           # JSON DTO、Schema、校验与映射
  Tests/
    Domain/
    Database/
    ImportExport/
    UpgradeFixtures/
    UI/
```

不预先引入微服务、远程 API、向量数据库、Neo4j、多 Agent 编排服务或复杂消息总线。上述目录是实施建议，不是已经创建的项目。

## 17. 关键测试与验收

| 场景 | 必须验证 |
|---|---|
| 单位 | kg/lb 多次切换不漂移；lb 编辑正确转回标准单位 |
| Session | 退出确认、恢复位置、强制终止恢复；没有 Pause 或前页 Finish |
| 完成 | 最后页 Finish 后状态持久化；重启仍 Finished；不能重复 Start |
| 历史 | Last/PR 只取实际有效组，同动作口径匹配 |
| 餐食 | 草稿不计摄入；已记录餐编辑不双扣；Undo 精确恢复原批次 |
| Dinner | 前四餐变化更新余量；用户晚餐草稿不被覆盖；未知营养有提示 |
| 交易 | 写入失败或库存不足时摄入与库存同时回滚；双击不重复 |
| 导入 | 非法文件、重复导入、版本冲突、日期范围、已执行记录保护 |
| 体重 | 日期排序、同日更新、空数据/单点图表、刻度与单位 |
| 日期 | 跨午夜、跨时区、计划日期与实际执行日期分开 |
| 备份 | 导出恢复前后 ID、记录数、关联和汇总一致 |
| 升级 | 旧数据库迁移、失败回滚、覆盖安装保留数据 |
| UI | 小屏、键盘弹出、数字输入、滚动、主题对比度、系统返回 |

## 18. 实施顺序

1. **基础骨架**：原生四 Tab、入口锁、主题、DatabaseStore、首版 migration。
2. **训练闭环**：计划实例、Session、逐组保存、kg/lb、Last/PR、完成状态与恢复。
3. **饮食闭环**：目录、草稿/实际、营养预算、备餐批次和事务库存。
4. **Body 与交换**：日期图表、计划 Schema、导入预览、七天报告、完整备份恢复。
5. **真机与更新验证**：键盘、锁屏、通知、异常退出、升级迁移、每周安装流程。

每阶段交付可运行增量；正式开始使用真实数据前，必须先通过备份恢复与覆盖更新测试。UI 原型的数据不直接当作正式健康记录迁移。

## 19. 家庭版本的扩展方向

当前保留 profile_id、稳定 ID、可版本化契约和独立 Repository。未来家庭版新增 household、成员、共享范围、服务端认证、同步变更日志与冲突处理。

不能通过共享同一个 SQLite 文件实现多设备家庭同步。家庭共享应通过正式同步协议与权限模型实现；届时业务服务和前端尽量复用，本地 SQLite 仍可作为离线数据层。

AI 接入也保留 Provider 边界：V1 是文件交换；将来符合接入条件时增加模型 API 或官方订阅共享适配器。MCP 只作为工具连接，不假设它自动提供模型调用额度。

## 20. 参考与设计边界

本文的表结构、分层、状态、文件契约和发布策略是针对 PRP 的工程设计建议，不是 Apple 或 SQLite 的产品承诺。开发者账号能力与最低 iOS 版本需在项目初始化时依据实际设备确认；现有 Plus 使用仍受订阅额度约束。

1. Apple — Using the file system effectively: https://developer.apple.com/documentation/foundation/using-the-file-system-effectively
2. SQLite — Foreign Key Support: https://sqlite.org/foreignkeys.html
3. SQLite — Write-Ahead Logging: https://sqlite.org/wal.html
4. Apple — fileImporter: https://developer.apple.com/documentation/swiftui/view/fileimporter(ispresented:allowedcontenttypes:oncompletion:)
5. SQLite — Backup API: https://sqlite.org/backup.html
6. Apple — fileExporter: https://developer.apple.com/documentation/swiftui/view/fileexporter(ispresented:item:contenttypes:defaultfilename:oncompletion:oncancellation:)
