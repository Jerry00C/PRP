# PRP 实际计划导入契约与首次导入说明

核对日期：2026-11-18（Asia/Shanghai）。本说明基于当前已实现的 Swift 代码，不是拟议接口。交付文件位于同一目录：

- `prp_plan.schema.json`：JSON Schema Draft 2020-12，包含全部计划嵌套结构。
- `prp_plan.first_import.example.json`：完整首次导入示例；不是个性化训练或营养处方。
- 本文件：Schema 无法表达的关系、数据库冲突规则及实测记录。

## 1. 实际入口与验证顺序

App 的 `PlanService.validate(data)` 委托 `PlanRepository.validate` 执行：

1. `ExchangeCodec.decode(PlanEnvelope.self, data:)`：大小/嵌套限制，以及 Swift Codable 类型、枚举、日期、数量解析。
2. `PlanStructure.validate(data)`：每层对象键集合必须精确匹配；未知字段和缺失字段均拒绝。
3. `PlanEnvelope.validate(today:)`：头部、循环、营养、餐次和引用关系校验。
4. `PlanService.preview(plan)`：数据库当前版本、重复导入、受保护会话、用户编辑草稿和预览指纹。
5. 用户确认后 `PlanService.apply(preview, replaceUserDrafts:)`：重新验证日期/版本/指纹，并在 SQLite 事务中落库。

App **不读取或运行通用 JSON Schema 引擎**。本次 Schema 是上述代码中可用 JSON Schema 表达的契约投影，外部工具应启用 `format` 验证。通过 Schema 不代表一定通过 App 的数据库业务检查。

代码位置（相对于项目根目录）：

- `PRP/Domain/Exchange.swift`：PlanEnvelope、ExchangeCodec、哈希。
- `PRP/Domain/PlanStructure.swift`：精确对象键集合。
- `PRP/Domain/Training.swift`：循环和训练处方。
- `PRP/Domain/Values.swift`：日期、质量、数量、营养类型。
- `PRP/Domain/Diet.swift`：食材、餐项及营养缩放。
- `PRP/Data/Repositories/PlanRepository.swift`：预览、冲突、事务应用。
- `PRP/Data/Repositories/TrainingRepository.swift`：动作与日程创建。
- `PRP/Data/Repositories/MealRepository.swift`：食材、模板、逐日草稿创建。

## 2. 首次导入的明确答案

| 问题 | 当前实际规则 |
|---|---|
| 谁生成 `plan_id`？ | 生成 JSON 的人或工具生成。App 不会补填缺失的 `plan_id`。 |
| 必须 UUID 吗？ | 必须是 `UUID(uuidString:)` 能解析的字符串。建议 UUID v4；当前代码没有限制 UUID 版本。 |
| 初始 `revision`？ | **1**。 |
| `base_revision`？ | **必须显式整数 0**。不能省略、不能 `null`、不能字符串 `"0"`。 |
| 同一计划后续版本？ | 保留 `plan_id`，若当前版本为 n，则 `base_revision=n`、`revision=n+1`。 |
| 新计划 ID？ | 没有数据库记录的 ID，其当前版本视为 0，必须从 1/0 开始。 |
| 需要 `profile_id` 吗？ | 不需要，也不允许。App 正常初始化建立本地 profile，导入服务使用该 profile。 |
| `exercise_id` 放在哪里？ | JSON 没有这个键。使用 `training.days[].exercises[].id`，同一对象内提供完整名称、器械、负重口径和组数处方。 |
| `food_id` 放在哪里？ | JSON 没有单独的这个键。`diet.food_definitions[].id` 声明食材，每个 `items[].food` 重复提供完整且一致的食材对象。 |

### 空数据库中的引用建立

正常全新安装会先建立 schema/migrations 和本地 profile，但没有食材、动作、计划或健康记录。随后一次计划导入事务：

1. 插入 `plans` 和 `plan_versions`。
2. 对 `food_definitions` 写入 `foods`（同 ID 已存在时更新食材定义）。
3. 为循环每天建立 workout template；对内嵌动作 ID 写入 `exercises`（同 ID 已存在时不覆盖目录行），并保存当前完整处方快照。
4. 为日期窗口逐日创建训练日程、营养目标、四个餐次草稿以及 App 自动创建的空 Dinner 草稿。
5. 更新 profile 时区并记录 import job。

计划版本、模板、逐日日程和数据库餐项行等内部 ID 由 App 生成。`items[].id` 是文件中的餐项身份，必须 UUID 且在同一餐内不重复；不要求跨餐唯一。食材定义 ID 在整个定义列表内必须唯一。动作 ID 当前不检查跨天/同天重复，也不检查同 ID 的不同处方名称是否一致；生成方应为同一语义动作保持相同 ID，为不同动作分配不同 ID。

ID 虽经过 UUID 语法检查，但计划、食材等字符串 ID 不统一大小写；同一引用和后续 revision 应保持原字符串形式，避免仅因大小写不同而被当作不同记录。

导入不创建真实摄入、训练会话、体重或库存批次，也不扣库存。示例餐项使用 `source: "external"`，不依赖空数据库里不存在的库存。`source: "inventory"` 也能通过计划导入，但将来 Log 时必须存在足量且营养参考匹配的批次。

## 3. 字段、单位与空值

Schema 中每层 `required` 和 `additionalProperties: false` 对应实际结构校验。**所有列出的字段必须出现**，包括空数组、空 summary/equipment（它们允许空字符串）和可空营养字段。

- 头部固定：`schema_version=1`，`type="prp_plan"`，`mode="replace_future_window"`。
- `units` 固定：`training_weight="mg"`，`food_quantity="milli"`，`nutrients="decimal"`。
- 质量：`weight.milligrams` 为整数，0–1,000,000,000；1 kg = 1,000,000 mg。零允许用于自重等训练。
- 食材数量：`milli` 为整数，计划中的 basis/quantity 都为 1–1,000,000,000。1000 表示 1 g、1 ml 或 1 piece；100000 g-milli 表示 100 g，不是 100 kg。
- 数量 `unit`：`g`、`ml`、`piece`。每个餐项 quantity.unit 必须与其 food.basis.unit 一致，不会自动换算 g↔ml↔piece。
- 营养：JSON 数字，由 Swift Decimal 读取；`kcal` 为千卡，`protein/carbs/fat` 为克。food.nutrition 是 **每 food.basis 数量**的营养；餐项营养 = 参考营养 × quantity.milli / basis.milli。
- 食材 nutrition 四个键均必填，每个值允许 `null` 或 0–100000 数字。`null` 表示未知，不会被当作 0；累计时传播未知。
- `diet.targets` 是每日目标：四项都必须为 0–10000 的数字，**不能 null**。
- 除 food.nutrition 的四个值外，计划结构中没有允许 null 的字段。
- `food.state` 精确枚举：`raw`、`cooked`、`readyToEat`（注意大小写；不是 `ready_to_eat`）。
- `load_basis`：`total`、`one_dumbbell`、`bodyweight`、`other`。equipment 是最多100字符的自由文本，不是器械枚举。
- `items[].source`：`inventory` 或 `external`；`food.source` 是非空营养来源文本，两者含义不同。
- `batch_ids` 必须显式为 `[]`，计划不得指定实际库存批次。

## 4. Schema 之外的业务规则与实际边界

### 日期与头部

- `effective_from/effective_to/anchor_date` 经过 LocalDate 的真实公历日期校验，格式为 `yyyy-MM-dd`，不允许不存在的日期。
- 今天按 **文件 timezone** 和服务时钟计算，不按 UTC 日期直接比较。
- `effective_from >= 今天`；允许今天，不允许过去。预览和 Apply 都重验，跨午夜可能导致原本通过的文件失效。
- `effective_to >= effective_from`，两端包含；日期差最多365天，即最多 **366个自然日**，不是365个日期。
- 当前没有“开始日最多距今多少天”的额外限制；不要把窗口长度限制误读成开始日限制。
- timezone 必须被 Foundation `TimeZone(identifier:)` 识别；推荐 `Asia/Shanghai` 等 IANA 标识。没有独立的100字符业务限制。
- exported_at 必须被默认 `ISO8601DateFormatter().date(from:)` 解析；建议使用示例格式 `2026-11-18T00:00:00Z`，不要依赖小数秒被接受。它不参与生效日期判断，代码不要求时间戳接近当前时间。
- app_version 是非空且最多50字符的字符串；当前不要求等于已安装 App 版本。
- revision 是1–1000000；base_revision 非负且必须 `revision == base_revision+1`，因此其实际最大值999999。

### 循环计划

- days 数量1–31；`cycle_length` **必须等于 days.count**，解析时直接检查。
- anchor_date 不要求等于 effective_from，也不要求在有效窗口内。
- 当日索引 = `((日期与anchor的日差 % 循环长度) + 循环长度) % 循环长度`；缺练不推迟循环，负偏移也可计算。
- 每天 title 非空且≤100字符，summary≤500字符，minutes为0–600整数。
- 每天0–20个动作；空 exercises 表示休息日。代码不额外要求休息日 minutes=0，也不要求非休息日 minutes>0。
- 每个动作 name 非空且≤100字符；equipment≤100字符；1–20组。
- 每组 reps 为1–200整数、rest_seconds为0–1800整数，weight范围见上文。
- 当前不额外验证动作排序唯一性、负重口径与器械匹配，也不根据训练分钟数推算处方是否合法。

### 食材与餐次

- 最多500个 food_definitions，ID列表不能重复。Schema 允许定义数组为空，但由于四餐均要求至少一项、且每项必须匹配定义，能成功导入的计划实际至少需要一个定义。
- 食材 name 非空且≤100字符，source 非空且≤500字符，estimated 必须布尔值。未知营养可为null；代码不要求 estimated=true 才能含null，也不核验来源真实性。
- 不验证 kcal 是否等于蛋白质/碳水/脂肪折算热量，不检查三大营养克数之和是否小于食材重量，不要求四餐营养总和等于每日目标。
- 必须恰好4个餐模板，slot_id集合恰好为 `breakfast/lunch/pre_workout/post_workout`，每个只出现一次；文件中不能增加 dinner。
- meal.title 非空且≤100字符；time为24小时 `HH:mm`；每餐1–30项且项ID在该餐内唯一。
- 每个 item.food 必须与 food_definitions 中某个元素 **完整值相等**（包括ID、名称、state、basis、四项营养、source、estimated），仅ID相同不足以通过。对象键顺序无关。
- Dinner 由 App 自动添加，title=`Dinner`，time=`FLEXIBLE`，初始items为空。

### 版本冲突、重复与历史保护

- 数据库按 plan_id 找 current_revision；不存在时视为0。没有同revision记录时，current_revision必须等于base_revision，否则报 Stale base revision。
- 同 plan_id + revision 已存在：规范化内容哈希相同则为重复，Apply无操作；哈希不同则拒绝。哈希编码前清空 exported_at/app_version，因此只改这两个字段不产生新内容版本；数组顺序等内容变化会影响哈希。重复文件仍先过当前日期等合法性检查，过期的旧文件不会因为“重复”而绕过检查。
- Apply重新计算版本、窗口内会话和餐数据指纹；预览之后发生相关编辑，必须重新预览。
- 窗口内已有 workout session 的日程不被新计划替换；已有任意摄入版本的餐草稿/历史不被替换（含撤销后仍存在的历史）。某日存在任意摄入时，当日营养目标也保留。
- 用户编辑过、且没有摄入历史的未来餐草稿，需要显式 `replaceUserDrafts=true` 确认才能替换。
- 新 plan_id 并不是追加一套互不影响的日程：profile+日期+slot具有唯一性，新计划同样可能替换重叠日期中未保护的草稿/日程。
- 只处理本次有效窗口，不会删除窗口以外的日程；循环模板、食材目录的变化不会重写既有实际记录中的快照。
- 写入处于同一事务，出错回滚，不允许部分成功。

### 输入安全和表示限制

- 文件非空，最多2,000,000字节；嵌套深度≤32（根深度0）。
- JSON数组≤20000元素，对象≤100个键，键≤100字符，字符串≤100000字符；具体业务字段通常更严格。
- 必须满足 Swift Int/Int64/Decimal 的可解析范围与精度；不要用JSON数学上有效但Foundation不能表示的极端指数数字。
- Schema字符串长度按Unicode码点计数，Swift `.count` 按Character计数，对组合字符/emoji可能不同；默认ISO8601解析与通用Schema date-time也不完全等价。App解析器是最终判断依据。

## 5. 示例的适用日期与使用方法

示例窗口 **2026-11-18 至 2026-11-24**，时区 Asia/Shanghai，anchor=2026-11-18，2天训练/休息循环，revision=1/base_revision=0。它可在2026-11-18及之前首次导入；2026-11-19及以后会因开始日在过去而拒绝。

以后使用时，将 effective_from 改为导入当天或未来日期，effective_to 改为该日后6天；如希望从循环第1天开始，同时将 anchor_date 改为effective_from。exported_at改为实际生成时间。固定日期文件不可能永久满足“不允许过去开始日”的规则。

新建独立计划时生成新 plan_id；如果要更新已经导入的计划，保留该ID并使用正确的revision/base_revision，而不是反复提交修改过的1/0。示例动作和营养值只是验证夹具，请按实际需求替换。

## 6. 测试方法与结果

测试使用仓库现有的 XCTest target 和真正的 PlanService、ExchangeCodec、PlanStructure、PlanEnvelope、SQLite migrations/repositories，没有另写模拟解析器。新增测试从测试bundle读取交付的 `prp_plan.first_import.example.json` 原始字节，未重写示例日期后再测试。

为隔离已有模拟器和用户手机，单独创建 `PRP-Import-Contract-Verification` 模拟器。数据库在 `FileManager.default.temporaryDirectory/PRP-first-import-<随机UUID>/empty.sqlite` 创建，只有正常迁移和profile初始化；测试关闭数据库后清理该临时目录。没有连接、导入或修改用户手机/原有模拟器数据库。

测试时钟固定为2026-11-18T00:00:00Z，即Asia/Shanghai当天08:00，保证将来可复现本次原始示例验收。

预期首次导入后：plans=1、plan_versions=1、foods=1、exercises=2、scheduled_workouts=7、daily_meals=35、meal_intakes=0、prep_batches=0、workout_sessions=0；外键检查无违规。7天动作数为[2,0,2,0,2,0,2]；重复Apply无新增。

负面/边界测试包括：缺失/null/字符串/负数base_revision、未知键、cycle_length不匹配、过去日期、超过366日窗口、空/超范围目标、完整食材引用不一致、非空batch_ids、空库base_revision=1；同时确认366日窗口和食材未知营养null可通过。原有ExchangeTests继续验证修订冲突、预览过期、用户草稿确认和实际历史保护。

### 实际验收结果：PASS

2026-11-18 执行全部5个 ExchangeTests，**5通过、0失败**。包括新增原始交付示例空库导入和业务边界测试，及原有3个导入/报告测试。实际行数与上述预期完全一致；外键检查通过；重复导入无新增。测试bundle内文件与交付示例逐字节一致。

Schema工具同时通过3个现有契约及新增首次导入示例的校验。此次没有修改App生产解析器、数据库写入逻辑或真实用户数据；收紧了原Schema中比代码宽松的可空目标、零食材数量、非空batch_ids和空名称等约束，并删除计划不引用的报告类型定义。

示例SHA-256：`a92d56f69dd9eaf555f7ed2c654c3361513d61f89a976656eb3510389aaa38c5`。

复现命令（模拟器ID仅对当前Mac有效）：

```sh
python3 scripts/validate_contracts.py
xcodebuild -project PRP.xcodeproj -scheme PRP -destination 'platform=iOS Simulator,id=1B0745DC-83EC-4F2B-A54D-34F1CE79DA63' -derivedDataPath .build-contract -parallel-testing-enabled NO -only-testing:PRPTests/ExchangeTests test
```

完整日志：`/tmp/prp-first-import-tests.log`。
测试结果包：`.build-contract/Logs/Test/Test-PRP-2026.11.18_16-40-15-+0800.xcresult`。
保留的测试输出摘录：`docs/archive/verification/FirstImportTests.log`。

首次运行曾因新资源未加入正确的测试bundle而失败（XCTUnwrap URL为nil），修正测试资源配置后重跑全部5项通过；不是解析器或示例数据错误。
