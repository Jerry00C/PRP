# PRP Health — Data Schema & Logic Spec (Train focus)

Nov 20, 2026 · @Jerry

## 概览与约定

这份文档是 PRP Health 模块（Train 为主，含 Diet 与目标）的开发参考，内容与 PRP\_UI\_Mock.html（导入文件 prp\_library / prp\_plan、导出文件 prp\_records，都是 schemaVersion 5；2026-11-29 瑜伽和跑步重新设计后从 4 升到 5，见 docs/mocks/PRP\_UI\_Mock\_v4\_YogaRun.html）一致。所有训练与餐食只能引用预设好的动作和食材。

- **ID**：字符串，全局唯一，由创建方生成（导入文件自带 id；App 内新建用 `前缀_时间戳`）。
- **日期**：`date` 为本地日期 `YYYY-MM-DD`；时间戳为 ISO 8601 字符串（含时区）。
- **单位**：重量统一存 kg（UI 可切换 kg/lb，仅显示换算）；时长存秒；跑步速度存 km/h（`speedKmh`，UI 可切 km/h / mph）；心率 bpm；食物克数为熟重 g。
- **顺序**：同一天的 session 用 `(date, order)` 唯一；同一 session 内的 workout 用 `(sessionId, order)` 唯一。`order` 从 0 开始，显示时 +1。
- **单一事实来源**：session 不存 workout 列表，workout 存 `sessionId`；workout 不存日期和时间，日期取自所属 session。

* **展示日期范围**（Train 日历、Diet 日历、Mine 目标的每日设定）：往后到 今天 + 14 天；往前到 今天 − 14 天。如果最早一条记录晚于 今天 − 14 天（App 刚开始用），就只显示到那一天。「记录」= 非 planned 的 session、有 Log 的餐、体重。到边界时不再翻页并提示。更早的记录在 Mine 的训练 / 饮食历史里看（近 6 周）。

本地状态（App 存储）的顶层结构：

| 键 | 内容 |
| --- | --- |
| `categories` / `exercises` / `supersets` | 动作库（动作、变体、超级组） |
| `sessions` / `workouts` | 训练安排与记录 |
| `active` | 当前进行中的训练运行态（不导出） |
| `savedMeals` / `logs` | 按天的餐食（Meal，每餐直接存食材；不再有保存的餐）。左边是 mock 里的旧键名，开发时用 meals |
| `batches` / `prepUse` | 冷冻备餐批次与用量（FrozenPrep / FrozenUsage） |
| `plan.targets` / `dayTargets` | 总 macro 设定、每日 macro 设定 |
| `weights` | 体重 |
| `unit` / `runUnit` | 显示单位偏好（kg/lb，km/h / mph） |

数据库版本 3（2026-11-29，瑜伽和跑步重新设计）：升级后第一次打开时一次性删除所有旧的瑜伽和跑步 session、它们的 workout 和记录、进行中的这类训练草稿，以及瑜伽动作、变体和用到它们的超级组。跑步动作和变体保留（旧的心率区间 / RPE / 配速字段读取时忽略，速度显示「速度待定」，重新导入新库文件即可）。力量、饮食和 Finance 不动；不可撤销，需要留底就在升级前导出。

## Train schema

三层结构：动作（ExerciseCategory）→ 变体（Exercise，带训练设置）→ 训练（TrainingSession 包含有序的 Workout，每个 Workout 是一个变体或一个超级组）。

```typescript
type CategoryType = 'weight' | 'yoga' | 'run';

// 动作（预设库）
interface ExerciseCategory {
  id: string;
  name: string;                 // 英文，如 "Barbell Bench Press"
  type: CategoryType;           // 只有 weight / run；瑜伽不用动作库（视频挂在 session 上，2026-11-29）
  targetMuscle: string[];
  cue?: string;
  video?: Video | null;
  prKg?: number | null;         // 只由 PR test 变体更新，可手动改；Week 1 全部为 null
}

type Video =
  | { type: 'youtube'; videoId: string; url: string }
  | { type: 'url'; url: string }
  | { type: 'file'; storageKey: string; fileName: string; bytes: number };

interface Exercise {
  id: string;
  categoryId: string;
  name: string;                 // 如 "3×8 @ RIR 2–3"
  setting: Setting;
}

type Setting =
  | { type: 'setsReps';
      sets: number;             // 1–20
      reps: number;             // 次数（有范围时为下限）
      repsMax?: number;         // 次数上限，如 12–15
      perSide?: boolean;        // 每侧（/侧），实际每组记一个次数
      weightKg: number;         // 0 = 待定（Week 1 摸底）；bodyweight 时为附加重量
      bodyweight?: boolean;     // 自重动作
      rir: number | null;       // RIR（有范围时为上限）；计划没写则 null
      rirMin?: number;          // RIR 下限，如 2–3
      restSec: number;          // 超级组内为 0
      isPrTest?: boolean }
  | { type: 'timed';
      sets: { seconds: number }[];   // 有范围时为上限
      secondsMin?: number;           // 如 30–45s
      perSide?: boolean;             // 每侧：计时按 2 倍
      restSec?: number }
  | { type: 'run'; segments: RunSegment[] };

// 跑步机的一段（2026-11-29）：时长、目标速度、目标坡度。心率区间 / RPE 写在 note 里
interface RunSegment {
  name: string;                 // Warm-up / Zone 2 Easy Run / Interval 1 …
  minutes: number;
  minutesMax?: number;          // 如 Long Run 40–50
  speedKmh?: number;            // 目标速度 km/h，1–25；不写 = 速度待定
  inclinePct?: number;          // 目标坡度 %，0–15
  note?: string;                // 如 "快走、轻松慢跑"、"Zone 2 · RPE 3–4"
}

interface SupersetExercise {
  id: string;
  name: string;
  exerciseIds: string[];        // A1, A2 …
  rounds: number;
  restBetweenRoundsSec?: number;     // 上限
  restBetweenRoundsSecMin?: number;  // 如 75–90s
}

type TrainingSession = {
  id: string;
  date: string;
  order: number;                // (date, order) 唯一
  title?: string;               // "Chest" / "Zone 2 Easy Run" …
  plannedStart?: string;        // "07:20"
  plannedMin?: number;          // 计划时长
  plannedMinMax?: number;       // 如 50–60
  status: 'planned' | 'inProgress' | 'done';
  startedAt?: string; finishedAt?: string; activeSec?: number;
  feel?: 'easy' | 'steady' | 'hard';
  editedManually?: boolean;     // 在 App 里改过计划（新建 / 编辑 / 只改这次）；卡片显示「✎ 手动修改过」
} & (
  | { type: 'weight' }
  | { type: 'yoga';             // 一个 YouTube 视频，没有 workout（2026-11-29）
      video?: { url: string; title: string; durationMin: number };  // 可不放（2026-11-29）；标题和时长自己填；有视频时 plannedMin = durationMin
      completed?: boolean;      // 记录后：完成 / 没做完
      note?: string }           // 备注，≤500 字
  | { type: 'run' }             // 只放一个跑步 workout；平均心率从记录里算
);

interface Workout {
  id: string;
  sessionId: string;
  order: number;
  exerciseId?: string;
  supersetExerciseId?: string;
  status: 'planned' | 'done' | 'skipped';
  skipReason?: string;
  actual?: ActualRecord[];
}

type ActualRecord =
  | { exerciseId: string; type: 'setsReps';
      sets: { setIndex: number; weightKg: number; reps: number; rir?: number; restSec: number }[] }
  | { exerciseId: string; type: 'timed';
      sets: { setIndex: number; seconds: number }[] }
  | { exerciseId: string; type: 'run';          // 2026-11-29：计时器总时长 + 两串带时间的记录
      durationSec: number;                       // 计时器从 0 开始的总时长
      distanceKm?: number;                       // Finish 时手填，可空，不自动算
      speedLog: { atSec: number; speedKmh: number; inclinePct?: number }[];   // 按时间排序
      heartLog: { atSec: number; bpm: number }[] };
```

约束：

1. session 里所有 workout 的动作类型必须等于 session 的 `type`（不允许混合）。超级组里的每个变体都要符合。
2. `video` / `completed` / `note` 只出现在 `type: 'yoga'` 的 session 上；瑜伽 session 没有 workout；跑步 session 正好一个跑步 workout（不放超级组）。
3. `ActualRecord` 只包含已完成的组/段；`setIndex`/`segmentIndex` 指向设置里的位置，可以跳号。
4. 超级组里的 setsReps 变体，组数取 `rounds`（忽略变体自己的 `sets` 和 `restSec`）。
5. 跑步暂不定义 PR。

## Train 展示与运行逻辑

训练以 session 为单位开始和结束；开始/结束时间和心率记在 session 上，每个 workout 只记实际做了什么。

### 派生计算

| 名称 | 规则 |
| --- | --- |
| 目标重量 `targetKg` | 就是变体的 `weightKg`（必填）；0 显示 Bodyweight。不再有 pctPR 换算 |
| workout 日期 | `sessions[workout.sessionId].date` |
| workout 类型 | 所属 session 的 `type` |
| 预计时长 `estSec` | setsReps：组数 × (40 s + restSec)；超级组：rounds × 每个变体 40 s + rounds × restBetweenRoundsSec；timed：Σ(seconds + restSec)；run：Σ minutes × 60 |
| 速度显示 | 存 km/h；显示 km/h（默认）或 mph，一位小数。没有配速（min/km、min/mi）了（2026-11-29）。分段目标写「11.5 km/h · 2%」，没写速度显示「速度待定」 |
| 跑步平均心率 | 心率记录的简单平均（四舍五入），另显示最高值；没有记录就不显示 |
| 跑步时长 | 计时器总时长 `durationSec`；session 的 `activeSec` 等于它 |
| 瑜伽时长 | 记录为「完成」时 `activeSec` = 视频时长 × 60（没有视频用计划时长；都没有就不计）；「没做完」不计时长 |
| PR 更新 | 只由 `isPrTest: true` 的变体更新：session 完成时取该变体实际最大 weightKg，大于当前 `prKg` 就更新并提示「新 PR」。普通变体做得再重也不更新；timed 和 run 没有 PR。Mine 里可手动修改 prKg |

### Train 页

- **Today 卡片**：「2 sessions · 5 exercises」。当天的训练**不分先后**（2026-11-29）：每个 session 一行「S1 Zone 2 Easy Run」，各有自己的按钮——Start；进行中的 → Resume；有别的训练在进行 → 「等 S2 结束」；瑜伽 → 记录 / 改记录；已完成 → ✓。全部完成 → ✓ 全部完成；当天没有安排 → Import。S1 / S2 只是计划编号，先做哪个都行，编号和顺序不变。
- **日历**：一周 7 天，固定周一到周日（与计划对齐），可前后翻周，不在今天时显示「回到今天」。超出展示日期范围的日子显示为灰色、不可点；翻到的周里选中第一个可点的日子。Diet 日历和 Mine 目标的每周设定同样按周一对齐。每格显示当天 session 类型（如「跑步+力量」）和「完成数/session 数」；当天所有 session done 时整格显示完成态。
- **选中日期列表**：按 `order` 列出 session 卡片，右上角「x/y sessions done」。
- **Session 卡片**：标题「SESSION n · RUN」「Run · 1 exercise」，状态 Planned / ● In progress / ✓ Done。信息行：planned 显示「\~N min」；inProgress 显示「Started HH:MM · x/y done」；done 显示「x/y done · z skipped · HH:MM–HH:MM · N min · ♥ bpm · 感受」（心率 = 跑步心率记录的平均）。只有今天的未完成 session 有 Start / Resume 按钮；已有其他进行中训练时不显示按钮，改为小字「S2 进行中」。
- **瑜伽卡片**（2026-11-29）：标题只写 session 标题（如「Recovery Yoga」），信息行「08:00 · 40 min」；下面是视频行（▶ 标题 · 「YouTube · 40 min」）和两个按钮「在 YouTube 打开 ↗」（打开链接，不改状态；装了 YouTube App 就在 App 里打开）和「记录」（只在当天及以前显示，没有 Start / 进行中）。**没有视频**时视频行换成「没有视频 · 自己练 · 编辑里可以加视频」，没有「在 YouTube 打开」，「记录」照常。记录后状态 Done，信息行「40 min · 记录于 08:46」（没做完或没有时长只写「记录于 08:46」），显示「✓ 完成 · 轻松」/「没做完 · 吃力」和备注，按钮变「改记录」。
- **瑜伽「记录」弹窗**：完成了吗（✓ 完成 / 没做完，默认完成）、感受（轻松 / 适中 / 吃力，可不选，再点取消）、备注（可空，≤500 字）、保存。改记录用同一个弹窗；记录时间保持第一次的。
- **Workout 卡片**（在 session 下方按 `order` 排列）：`#n`、动作名、变体名、设置摘要（如「5 × 5 · 32.5 kg · RIR 2 · 休息 2:30」；timed「3 组 · 60s / 45s / 30s」；run 列出各段「Warm-up 5′ · 6.0 km/h · 1%」）。超级组显示 A1/A2 子行和「N 轮 · 每轮休息」。skipped 的 workout 显示 Skipped 标签、划掉的标题和原因（没填显示「未填写」）；done 的 workout 显示实际摘要（组数与最佳重量 × 次数 / 计时总时长 / 跑步「30:12 · 5.2 km · ♥ 142」）。

### Session 状态

| 从 | 到 | 触发 |
| --- | --- | --- |
| planned | inProgress | Start：写入 `startedAt`（已有则保留） |
| inProgress | inProgress | Save & exit：Session 时钟暂停，草稿保留，正在计时的一组 / 段作废，可 Resume；App 被关掉：下次打开时暂停在切到后台的那一刻（见「统一的训练流程」） |
| inProgress | done | Finish （不要求有完成的 workout）：写入 `finishedAt`、`activeSec`、`feel` |
| planned | done | 瑜伽「记录」：写入 `finishedAt`（记录时间）、`completed`、`feel`、`note`、`activeSec`（完成 = 视频时长，没有视频用计划时长）。瑜伽没有 inProgress |
| done | done | 「编辑记录」/ 瑜伽「改记录」：改记录本身（见下「改过去的记录」），时间不变 |
| done | planned | 在历史里「删除记录」：清除时间/感受/瑜伽记录，所有 workout 回到 planned 并删除 actual 和 skipReason |

Workout 在 session 完成时：有完成的组/段 → `done` 并写入 `actual`；一组都没做 → `skipped`，写入用户填的 `skipReason`（没填就不存）。workout 只在 session 结束时变为 skipped；未开始或进行中的 session 里，workout 都是 planned。同一时间只能有一个进行中的 session。

inProgress 只会去往 done，不会回到 planned。一项都没完成也照样 done，这时所有 workout 都是 skipped。

### 训练中的画面

顶部：Exit、「S{n} · 第 i / N 项」、右侧单位切换（kg⇄lb 或 km/h⇄mph）或 Auto 开关；示范视频（来自当前动作的 category，跑步不显示）；Session 计时与暂停；各 workout 的进度条（按预计时长分宽度，可点击跳转）；底部 Back / Next，最后一项为 Finish。草稿按变体预填目标值。瑜伽不进这个画面（只有「记录」）；跑步是单独的一页（见下「跑步」）。

**统一的训练流程（力量；跑步只用其中的草稿、Exit、App 被关掉和提交规则）**

- **翻页自由**：每个 workout 一页，「← Back」「Next →」和进度条随时可用，不需要先填完、打勾或确认。Finish ✓ 只在最后一页。回到一页时停在第一个未完成的组 / 段；已完成的组仍可改数值或取消。
- **草稿 vs 记录**：训练中填的一切都是草稿，只有 Finish → Save 才写入记录。「有记录」的标准：力量 = 打了 ✓（只填数字不算，但数字保留在草稿）；计时 = 完成了这一组；跑步 = 计时器走过或有任何一条记录。
- **计时器要按 Start**：计时动作每组按一次「▶ Start」；跑步按一次「▶ Start」后从 0 往上走（见下）。组间休息在打勾 / 完成后自动倒计时。Session 总时长在 Start session 时开始；跑步的 session 时长就是它的计时器。
- **到目标时间提醒**：震动 + 提示音。Auto（只在计时动作页右上角，每次训练默认开，不记住）：开 → 到时间自动完成这一组、记目标秒数；关 → 继续计时并显示红色超时（+0:08），点「完成这一组」记实际时长。两种都不自动翻页，下一组要再按 Start。
- **离开就停**：计时中要翻页、切到同页另一组、点 Finish 或 Exit，先弹「还在计时，离开会停止，这一次的计时不保存」：留在这里 / 停止并离开。确认后这一次计时作废。只是看看不算离开：跑步点后面的段弹出只读预览（时长、目标、备注），计时不停；停着时预览里可选「从这一段开始」。点已计时的段可改配速或改为跳过。
- **退出（Exit → Save & exit）**：训练仍是 inProgress，草稿全部保留，不写记录；Session 时钟暂停，正在计时的那一组 / 段作废。Resume 回到原页。
- **切到别的 App**：计时照常走。**App 被关掉**（用户划掉或系统清掉）：下次打开时训练暂停在切到后台的那一刻，当时的计时作废，提示「App 被关闭过，训练已暂停」。实现：切到后台时记 hiddenAt，切回时清掉；冷启动时发现有进行中的训练就按 hiddenAt（没有则按最后一次心跳）暂停。限制：切走很久后被系统清掉，这段时间不算。
- **提交（Finish → Save）**：弹窗逐项说明记了什么、没记什么：力量「N 组没有打勾 → 不记录」（数字还在，要算就回去打勾）；计时「N 组未完成 → 不记录」；跑步「N 段没有计时 → 不记录」，以及「N 段有计时、没有配速 → 填了才记录」（弹窗里直接填，不填按跳过）。一组都没记的项显示 Skipped 卡片（原因可选）。点 Back 回去补；Save 后只存有记录的组 / 段。

1. **setsReps**：显示 Last（上次该变体最重的一组）和 PR。每组可改重量、次数，打勾完成。次数有范围时预填上限（12–15 预填 15），RIR 预填计划值（有范围时为上限）；reps 和 RIR 标签旁小字显示计划区间（如「reps 12–15」「RIR 2–3」）。实际 `restSec` = 本组与上一个完成组的打勾间隔；打勾后开始休息倒计时（变体 restSec，可重置或 Skip）。
2. **超级组**：按轮显示，每轮 A1 → A2 …；休息条显示建议区间（如「建议 1:15–1:30」），计时按上限。最后一个变体打勾后开始 `restBetweenRoundsSec` 休息，轮内不休息。
3. **timed**（力量计时与瑜伽）：每组一个标签，环形计时。未开始时环里显示目标时长和「▶ Start」；计时中显示剩余时间、「✓ 完成这一组」和「↻ 重新计时」；完成后显示实际秒数，可撤销。目标默认取区间上限（perSide ×2）；有 secondsMin 时环下方显示「计划区间 a – b」；−5s / +5s 只调本组目标，限制在 \[secondsMin, seconds\] 内（没有区间时 5 s–60 min），只影响本次运行。Auto 与到时提醒见上面「统一的训练流程」。完成一组后开始休息倒计时（restSec），并选中下一个未完成的组，不自动开始、不自动翻页。
4. **run（跑步机，2026-11-29，mock v4 §2）**：一页，从上到下：
   - **计划**（标题「计划 · 30 min」）：每段一行「Warm-up · 0–5′ … 6.0 km/h · 1%」，按计时器时间高亮当前段（▶），过了的段划掉，当前段的 note 显示在下面；超过计划总时长后都不高亮，右上写「已超过计划 +2:10」。只是提示，不倒计时、不自动换段。
   - **计时器**：从 00:00 开始，进页面后按「▶ Start」才走（Start session 时不自动开始）；「❚❚ 暂停」/「▶ 继续」；「■ 结束」打开 Finish。Exit 后 Resume 回来是暂停的。
   - **两个按钮**「＋ 速度 / 坡度」「＋ 心率」：没按过 Start 时不能点；计时中或暂停时都能点，计时器不停。记录的时间取**按下按钮那一刻**的计时器时间。速度 / 坡度弹窗预填上一条，还没有记录时预填当前段的目标；速度必填 1–25 km/h（mph 换算），坡度可空 0–15。心率 30–250 的整数，预填上一条。
   - **两列记录**：「速度 · 坡度 · km/h」和「心率 · bpm」，左边是时间（mm:ss），最新的在上面。点一条可改数值或删除，时间不能改。
   - App 被关掉：照「统一的训练流程」暂停在切到后台的那一刻，已记的都在。
5. **Finish 弹窗**：有完成组的项显示「x/y → done」；一组都没做的项显示为 Skipped 卡片：一个可选的原因输入框（≤200 字）和快捷原因 No time / Fatigue / Pain / injury / Equipment busy / Swapped exercise（点一下填入，再点取消，可继续编辑）；跑步显示计时器总时长、「速度 / 坡度 N 条 · 心率 N 条（都会保存）」和距离 km（可选，手填，0–100）；没有 RPE、没有平均心率输入；所有类型可选感受。跑步没按过 Start 也没有记录 → Skipped。
6. **未记录的组 / 段**：Finish 弹窗里的提示规则见上面「统一的训练流程 → 提交」。超级组的组号写「A2 第 3 轮」。

**Week 1 计划带来的展示规则**：

- Session 卡片显示 title、计划开始时间和时长（「Yoga · 9 exercises」「07:20 · 45 min」）；Today 卡片列出「S1 Zone 2 Easy Run · S2 Back」。
- 设置摘要：「3 × 12–15 · 重量待定 · RIR 2」「2 × 8/侧 · 重量待定 · RIR 3」「2 × 30–45s」；weightKg 0 且非自重 →「重量待定」，自重 →「Bodyweight」。
- 力量每组一行：kg / reps / RIR / ✓。重量待定时 kg 框为空，必须填写后才能打勾；RIR 预填计划值，可改可清空。
- 跑步分段目标显示「11.5 km/h · 2%」，没写速度显示「速度待定」；心率区间、RPE 写在分段 note 里。
- 跑步历史显示「30:12 · 5.2 km · ♥ 142」。

### Mine

- **分页**：动作 / 训练 / 饮食 / 食物 / 目标。
- **动作库**：搜索（名称、部位）、类型筛选（全部/力量/跑步；瑜伽不在动作库）。行：视频缩略、名称、类型 · 部位 · 变体数、PR。详情：视频、PR（由 PR test 变体更新，也可手动修改）、名称、类型、部位、要点、视频链接或本地上传；变体列表（设置摘要、PR test 标记、最近 3 次实际、ID）；新增变体：setsReps 必填组数、次数、重量（自重填 0）、RIR，可选休息和「PR 测试」；timed 填逗号分隔的每组秒数；run 每行「名称 分钟 [速度 [km/h|mph]] [坡度%]」（如 `Z2 20 11.5 km/h 2%`、`Warm-up 5 6 1%`、`Walk 2`；速度不带 %，坡度带 %）。新建动作只能选力量 / 跑步。
- **删除限制**：被任何 workout 或超级组引用的变体不能删；有训练安排或记录的动作不能删。
- **训练历史**（近 6 周）：顶部是日期筛选（见下）。统计按所选日期：训练次数、总时长（ΣactiveSec）、每周平均次数。按日期分组列出 done session：「S1 · 力量 · 3/4 项 · 跳过 1」、时间段、心率、分钟数，下方按 order 列出每个 workout 的状态标签（✓ 动作名 = done，绿色；✕ 动作名 · 原因 = skipped，橙色，没填原因显示 Skipped）；跑步 session 再加一行「30:12 · 5.2 km · ♥ 142」；瑜伽一行「S1 · 瑜伽 · Recovery Yoga」、「记录于 08:46」、标签「✓ 完成」（绿）/「没做完」（橙）和感受。详情列出每个 workout 的每组实际值，skipped 的显示原因；跑步详情是时长、距离、心率（平均 · 最高 · N 条记录），再列两种记录（时间 → 值）；瑜伽详情是视频标题（没有视频写「没有视频」）、完成了吗、备注。可「编辑记录」（见下）和删除记录。
- **饮食历史**（近 6 周）：顶部是同一个日期筛选。统计按所选日期：日均 kcal、日均蛋白（只算有记录的天）、有记录天数 / 总天数。每天一行：日期 · N 餐、P/C/F、餐次名称、当天总 kcal 与占当天目标的百分比。点开看当天每餐（餐次、loggedAt、保存的餐名、食材、kcal）。只算已 Log 的餐。
- **Home 入口**：Health 卡片显示近 7 天 done session 数和 ΣactiveSec 分钟。

**历史日期筛选**（训练、饮食两个分页共用）：预设「近 7 天 / 近 2 周 / 近 4 周 / 近 6 周」，默认近 6 周；「自定义」显示开始、结束两个日期框，可选范围限在今天 − 6 周到今天，开始晚于结束时自动对齐。下方一行显示所选范围、天数和最早可查日期。

### 编辑训练计划（2026-11-28）

- **入口**：Train 页选中今天或以后的日子时有「＋ 训练」；planned 且日期 ≥ 今天的 session 卡片有「编辑」，改过的显示「✎ 手动修改过」。进行中 / 已完成的不能改（「只能修改还没开始的训练」）。
- **新建**：选类型（力量 / 瑜伽 / 跑步）、标题（≤40 字）、开始时间 HH:MM（可空）、计划时长 1–600 min（可空，瑜伽在编辑页填）→ 打开编辑页。新 session 的 order 排在当天最后。瑜伽在编辑页选好视频（或不放）才保存。
- **编辑页**：日期（可改到今天及以后的别的天，换天后排到那天最后）、类型（有动作时不能改）、标题、开始时间、时长；动作列表可拖动 ≡ 调整顺序、✕ 移除；「＋ 添加动作」打开选择器（按动作分组列出同类型变体，可搜索，多选后「加入 · N」；也列出同类型超级组；可「＋ 新动作」）。动作类型必须和 session 一致。**瑜伽**：动作列表换成视频三个框——YouTube 链接（youtube.com / youtu.be）、视频标题（自己填，1–100 字）、时长分钟（1–600）；有视频时计划时长 = 视频时长，计划时长框隐藏。视频可不放（2026-11-29）：三个框都空着，计划时长自己填；填了任何一个就要三个都对；「不放视频」一键清空。下面是「用过的视频」：以前所有瑜伽 session 的视频（含还没做的），按日期从新到旧，同一个 YouTube 视频只列一次（用最后一次填的标题和时长），不含正在编辑的这次，最多 10 个；点一下填入三个框（当前这个打 ✓）。不单独存视频库，删掉的 session 的视频也就不在列表里。**跑步**：只放一个跑步计划（多段），不放超级组。「删除这次训练」点两次确认，连同它的 workout 一起删除。保存后 `editedManually = true`。
- **调整组数和重量**（编辑页里已保存的动作「调整」）：表单按变体类型（setsReps：组数、次数、次数上限、重量、RIR、休息；timed：每组秒数、休息；run：每段名称 / 分钟 / 速度 / 坡度）。两个操作分开：
  - **只改这次**：复制成新变体「原名 · MM/DD」，只给这个 workout 用，其他安排和原变体不变；立即生效（即使之后取消编辑页）。
  - **改动作库里的变体**：直接改变体，所有引用它的未完成安排跟着变；已完成的记录（actual）不变。
  - 超级组的调整只改轮数（1–20）和每轮休息（90 或 75–90 秒），同样分「只改这次」（复制超级组）和改库。
- **新建超级组**（Mine 动作库「＋ 超级组」或选择器里）：名称、2–6 个同类型变体（不能重复）、轮数（默认 3）、每轮休息（默认 75–90）。
- **编辑已有变体**：Mine 变体行「编辑」，表单同上，等于「改动作库里的变体」。
- 跑步「调整」的速度是一个值（km/h 或 mph），空着 = 速度待定。

### 改过去的记录（2026-11-29，mock v4 §4）

- **入口**：Mine → 训练历史 → 点开一次训练 →「编辑记录」。历史里能看到的 done session 都能改（今天 − 6 周到今天）。瑜伽是同一个「记录」弹窗（Train 卡片上的「改记录」也一样）。
- **能改的**：时长（力量：分钟；跑步：计时器时长 mm:ss）、感受；力量每组的重量（按当前单位）/ 次数 / RIR，✕ 删一组，「＋ 加一组」（预填上一组，没有组时按变体目标）；计时组的秒数；跑步的距离（可清空）和两种记录——这里**时间也能改**（mm:ss，不超过时长），可加可删，保存时按时间重新排序。
- **组删光了** → 这一项变 Skipped（可填原因）；Skipped 的项补一组 → 变 Done。没碰过的跑步 Skipped 项保持 Skipped。时长没改就保持原值。
- **不变的**：开始 / 结束时间、计划、PR、「✎ 手动修改过」。不留痕。
- **校验**：重量 0–500 kg、次数 1–100、RIR 0–10 或空、计时 1–3600 秒、时长 0–600 分钟；跑步时长必填，速度 1–25 km/h、坡度 0–15、心率 30–250、距离 0–100 km。

## Diet 与 macro 目标

每天吃什么由按天的 Meal 记录决定：没有模板、没有保存的餐，每餐直接存食材；某天某餐没有记录 = 「没有」。食材库共 17 条（11 种食物 + 6 种补剂）。

```typescript
type MealSession = string;   // 餐次 id：内置 'wakeup' | 'breakfast' | 'lunch' | 'preWorkout' | 'postWorkout' | 'dinner'，自定义 'mt_<n>'；不记时间

// 餐次设置（2026-11-28，原来「每天固定 6 个」改为可设置的列表）；没改过时就是内置 6 个
interface MealType {
  id: string;                   // 内置的 id 不变
  name: string;                 // 1–12 字，不能重名（不分大小写）；内置默认 Wake-up meal / Breakfast / Lunch / Pre-workout meal / Post-workout meal / Dinner
  order: number;                // 显示顺序
  hidden?: boolean;             // 隐藏：Diet 页和整天计划里不出现，历史照常显示
  builtIn?: boolean;            // 内置：可改名、隐藏、排序，不能删
}
interface Macro { kcal: number; protein: number; carb: number; fat: number }   // kcal = P×4 + C×4 + F×9

interface Ingredient {
  id: string;
  name: string;                         // "Ground Chicken Breast 鸡胸肉碎（生）"
  category: 'food' | 'supplement';
  unit: { kind: 'per100g' | 'piece' | 'scoop'; label: string };  // App 只用 g / 个 / scoop：serving、cup、肌酸 5g 都记 1 scoop，粒记 1 个
  macro: Macro;                         // 每个 unit（100 g / 1 个 / 1 scoop）
  macroTags?: ('protein' | 'carb' | 'fat')[];  // 可多个，如牛肉碎 / 鸡蛋 / 花生酱 = 蛋白质 + 脂肪；不填则按热量占比自动判断
}
// 肉类按生重、米和燕麦按干重、香蕉按去皮重量；碳水/蛋白质/脂肪标签按热量占比最高自动判断

interface PortionItem { ingredientId: string; qty: number | null }   // null = 适量，不计 macro；个 必须为整数；scoop 为 0.5 的倍数（如 Whey 0.5 scoop）

interface Meal {
  id: string;                           // `${date}:${mealSession}`
  date: string;
  mealSession: MealSession;             // (date, mealSession) 唯一；没有记录 = 「没有」
  status: 'planned' | 'logged';
  items: PortionItem[];                 // 计划食材（没有模板，每餐直接存）
  note?: string;                        // 如 "自制饺子"
  skipped?: boolean;                    // 当天不吃
  logged?: { items: PortionItem[]; macro: Macro; loggedAt: string };
}

interface MacroTarget { macro: Macro }                           // 总设定：2650 / P 200 / C 282.5 / F 80
interface DailyMacroTarget { date: string; macro: Macro; note?: string }

// 冷冻备餐（暂不改设计，和餐食不联动：用户手动记录用量）
interface FrozenPrep { id; type: 'chickenMince' | 'rice' | 'beef'; date; rawG; cookedG; ratio; remainingG }
interface FrozenUsage { id; date; type; grams; source: 'manual'; allocations: { frozenPrepId: string; grams: number }[] }
```

展示逻辑：

- **当天目标** = 当天的 DailyMacroTarget，没有则用 MacroTarget。摘要卡片显示「已摄入 / 目标 kcal」。
- **餐次设置**（Diet 标题旁「餐次 ⚙」，整页）：拖动 ≡ 排序、点名称改名、开关显示 / 隐藏，改动立即保存。内置 6 个标「内置」，不能删；自定义的可新增（「新餐次，例如 下午茶」+ 添加），没用过可删除，用过的只能隐藏。至少保留一个显示的餐次。
- **餐卡片**：每个显示的餐次一张，按餐次设置的顺序和名称（默认 Wake-up → Breakfast → Lunch → Pre-workout → Post-workout → Dinner），不显示时间。隐藏的餐次不出现（那天已有的记录仍算进已摄入，历史里照常显示）；整天计划同样只列显示的餐次，「清空」也只清显示的餐次。食材显示数量 + 单位，qty 为空显示「适量」；补剂行用灰色。有 note 的显示在餐名下。底部 kcal 和 P/C/F。
- **状态**：Planned 或「✓ Logged · HH:MM」。可「不吃」（跳过）、Edit（增删食材、改数量，留空 = 适量）、Log / Undo。
- **没有记录的餐**：虚线卡「没有 · 这餐不进食」和「＋ 安排」，点击建一个空餐并打开编辑器。晚餐不再自动给建议，和其他餐一样。
- **整天的饮食计划**（2026-11-28，mock v3 §3）：Meals 页「这一天的计划」一行——**编辑整天**：一页列出这天所有餐次，顶部实时显示计划合计（已 Log 的按记录的 macro）和当日目标（可跳去改当天目标）；每餐增删食材、改数量（留空 = 适量，规则同单餐编辑），已 Log 的只读（要改先 Undo），保存时一次写入：有食材的餐建为 / 更新为 planned，清空了的餐删除，没填的不建，「不吃」保留。没有计划的日子同样可用（= 新建这天的计划）。**清空**：确认一次后删除这天所有没 Log 的餐，已 Log 的保留，当天 macro 目标不变。
- **删除单餐**：没 Log 的餐卡多一个「删除」（点两次确认），这餐回到「没有」；已 Log 的先 Undo。
- **热量计算**：由 App 按食材库计算，不存计划里的热量（Week 1 算出的每天合计与计划一致）。
- **Log**：写入 logged 和 loggedAt，不再自动扣减冷冻备餐。
- **Prep**：冷冻备餐卡片照旧（剩余熟重、批次、raw→cooked 换算器、新一批），用量只能手动记录（Log usage，先进先出）。
- **Mine → 食物**：分食物 / 补剂，食物自动带碳水 / 蛋白质 / 脂肪标签（0 kcal 的食物不带标签，如蔬菜，选择器里归入「其他」）；Mine → 目标和饮食历史见 Mine 一节。

## 示例数据、导出与导入

**Clear**（2026-11-29）：首页 Health 卡片的 🗑 打开确认框，写「会删除：训练 11 次 · 动作 20 个 · …」（没有记录时「Health 里已经没有记录了。」），说明保留什么，按钮「先导出」「取消」「清除」（再点一次确认）。删除 Health 的全部数据：训练（计划、记录、进行中的草稿）、动作库、饮食、食材、每日目标、体重、备餐、总 macro 设定、自定义餐次、手动修改标记；保留单位设置和 `seededAt`（不会再写入示例数据）。Finance 不动：它链接的 Health 食材 id 要重新导入动作库才连得上，已 Log 的餐删掉后结算也不再扣。一个事务，不能撤销。Week 1（11/23–11/29）的真实训练计划已作为示例写入：20 个动作、20 个变体、4 个超级组、11 次 session、17 个 workout（2026-11-29 起瑜伽是 session 上的一个视频，3 天瑜伽各挂一个示例链接，需换成自己的视频；跑步分段的心率区间 / RPE 移到 note），替换了 11/23 起的示例安排。App 内置一份示例数据，第一次打开时写入，用于手机测试；内容覆盖整个展示日期范围。

| 数据 | 范围 | 内容 |
| --- | --- | --- |
| 训练 | 今天 − 6 周 … 11/22；11/23–11/29 | 过去为按星期生成的示例记录（含 skipped、心率）；11/23 起是 Week 1 真实计划（11 次 session） |
| 动作库 | — | Week 1 的 35 个动作、35 个变体、4 个超级组，加旧示例动作；PR 全部为空 |
| 餐食 | 今天 − 6 周 … 11/29 | 11/23–11/29 是 Week 1 真实食谱（planned）；之前的日子按星期套用 Week 1 对应那天，过去的为 logged |
| 食材库 | — | 17 条：11 种食物 + 6 种补剂 |
| macro 设定 | — | 总设定 2650 / 200 / 282.5 / 80；11/23–11/29 每天单独设定 |
| 体重 | 过去 6 周 | 每天一条 |
| 冷冻备餐 | — | 鸡胸肉碎 2 批、米饭 1 批、牛肉 1 批，1 条手动用量 |

**给正式 App 的种子数据**：上表是 mock 用来演示的数据。正式开发不用这份演示数据，只用两份 JSON：PRP\_library.json（20 个动作 / 20 个变体 / 4 个超级组 + 17 种食材）和 PRP\_plan\_week1.json（11 次 session / 17 个 workout / 42 餐 / 7 天 macro 设定）。不生成过去的假记录。

### 导出（已实现）

Home → Health 卡片的 Export 图标 → 选日期范围 → 下载 `PRP_health_<from>_<to>.json`（`type: "prp_records"`, `schemaVersion: 5`）。计划和实际记录都在里面：

| 字段 | 内容 |
| --- | --- |
| `sessions` | 范围内所有 session（planned / inProgress / done，含时间、感受；瑜伽带 `video`、`completed`、`note`） |
| `workouts` | 这些 session 的 workout（planned / done / skipped，含 actual 和 skipReason；跑步 actual = `durationSec`、`distanceKm?`、`speedLog`、`heartLog`） |
| `meals` | 每天每餐：`items` 为计划食材 + `plannedMacro`；已 Log 的再带 `logged { items, macro, loggedAt }`；跳过的带 `skipped: true` |
| `weights` | `{ date, kg }` |
| `macroTargets` | 总设定 + 范围内的每日设定 |
| `mealTypes` | 全部餐次（含隐藏的）：`{ id, name, order, hidden, builtIn? }` |
| `refs` | 用到的动作、变体、超级组、食材（方便单独阅读，不含视频） |

### 导入（已实现）

目标：动作库和食材库可以提前单独导入；每周只导入计划。计划里如果引用了新动作或新食材，必须先通过校验。

1. **两种文件**：`prp_library`（categories / exercises / supersets / ingredients）和 `prp_plan`（sessions / workouts / meals / dailyMacroTargets，可选附带 `library` 字段携带新动作、新食材）。
2. **只导入计划**：plan 文件里 session / workout 必须是 planned，meal 必须是 planned；带 actual / logged 的条目拒绝。
3. **引用解析**：每个 exerciseId / supersetExerciseId / ingredientId 先在 App 库里找，再在文件的 `library` 里找；都没有 → 报错并列出缺失的 id，整个文件不导入。
4. **新库条目校验**：字段完整、类型合法（动作只能 weight / run，`type: "yoga"` 的动作报「瑜伽不用动作库」；setsReps / timed / run）、数值范围（跑步分段 `speedKmh` 1–25、`inclinePct` 0–15、`minutesMax` ≥ `minutes`；旧的 hrZone / rpe / pace 字段忽略）、单位只能 g / 个 / scoop、macro 满足 P×4 + C×4 + F×9（允许 ±1 kcal）、workout 的动作类型等于 session 类型。
5. **同 id 冲突**：文件里的库条目与 App 里同 id 但内容不同 → 预览里标出，默认保留 App 的，用户可选「用文件覆盖」。
6. **预览与确认**：显示新增动作 / 变体 / 食材数量和名称、session / workout / meal 数量、会被覆盖的日期；确认后才写入。
7. **覆盖规则**：文件里出现的日期，替换 App 里这些日期的 planned session、planned meal 和每日 macro 设定；inProgress / done 的训练和已 Log 的餐保留。
8. **整个文件拒绝的情况（补充）**：文件里的 session / workout id 与 App 内已开始或已完成的 session（及其 workout）id 重复 → 报错并列出 id，不导入；g 的 qty 必须 > 0（不写 qty = 适量）；食材 unit.label 只能是「100 g」「1 个」「1 scoop」，并与 kind 对应。
9. **总 macro 设定**：plan 文件带 macroTarget 时，预览显示「App → 文件」对比和一个「替换 App 的总设定」勾选框，默认不替换。每日设定仍按覆盖规则替换。
10. **单位换算**：库里只存 g / 个 / scoop。serving、cup、粒等换算在做计划时完成，App 不做。
11. **手动修改提示**（2026-11-28）：在 App 里新建 / 编辑过的 session（`editedManually`），以及饮食被手动改过的日子（编辑整天保存、单餐 Save draft、删除这餐、清空、不吃 / 恢复、＋ 安排；只 Log / Undo 不算；存为 `manualDietDays`），如果落在会被覆盖的日期里，预览和确认框显示「⚠ 12/01、12/03 有手动修改的安排（训练 2 次、整天饮食 1 天），导入会和其他日期一样被覆盖。」默认照常覆盖；导入写入后这些日期的标记清掉（被替换的 session 本身就没了）。每日 macro 设定单独改过不算手动修改。
12. **瑜伽和跑步**（2026-11-29）：瑜伽 session 的 `video` 可不写；写了就要是 YouTube 链接、1–100 字标题、1–600 分钟 `durationMin`（否则「瑜伽 session 的 video 需：…」）；不能有 workout，没写 `plannedMin` 时取视频时长；别的类型不能写 `video`。跑步 session 正好一个 workout，且是跑步变体（不是超级组）。

文件格式：`schemaVersion: 5`（4 的文件报「需要 schemaVersion: 5」，要按新格式重新生成）。瑜伽 session 例：`{ "id": "s_1129_0", "date": "2026-11-29", "order": 0, "type": "yoga", "status": "planned", "title": "Recovery Yoga", "plannedStart": "08:00", "video": { "url": "https://www.youtube.com/watch?v=…", "title": "40 Min Gentle Yoga", "durationMin": 40 } }`。`prp_library` = `{ categories, exercises, supersets, ingredients }`；`prp_plan` = `{ library?, macroTarget?, dailyMacroTargets, sessions, workouts, meals }`，其中 meal 为 `{ date, mealSession, status: 'planned', items: [{ ingredientId, qty }], note? }`；可选 `mealTypes: [{ id, name }]`：meal 用到 App 没有的餐次时必须在这里写名称（id 为字母、数字、_ 或 -，名称 1–12 字），导入时新建为自定义餐次（排在最后）；名称和 App 已有餐次相同的直接归到那个餐次；没被导入的餐用到的不建。都找不到 →「未知餐次：x」，整个文件拒绝。日期范围只对计划文件生效。示例文件：PRP\_library.json、PRP\_plan\_week1.json（导入页也可直接下载或载入）。

## 待定事项

待定：

- [ ] 冷冻备餐重新设计（生肉 / 干米计重与熟重库存如何对应；要不要与餐食联动）。
- [ ] 过去日期是否改为只显示有计划的日子。
- [ ] Clear（清空数据）的规则。

## 保存的计划、超级组管理、跑步倒计时与时间段、删除 Prep（2026-12-06，docs/mocks/PRP\_UI\_Mock\_v7\_Plans.html）

- **超级组**：动作库「全部」最下面「超级组 · N」，或筛选「超级组」。点开可改名字、动作（A1、A2… 顺序）、轮数、每轮休息；被训练用过不能删；有记录后不能换动作。超级组里组数 = 轮数：1 轮 = 每个动作一组，再休息；变体自己的组数和组间休息不用。
- **键盘**：点输入框以外的地方收起键盘（全 App）。
- **动作页历史**：每个动作页最下面，默认收起（上次日期 · 最好一组 · 次数）。点开按时间取最近 4 次（这个变体和同动作其他变体一起），「全部 / 这个变体 / 其他变体」只在已取的里面分类；「更多」再取 4 次。
- **跑步**：正计时上面一行倒计时（自己输入 0:01–99:59，开始 / 暂停 / 清零，到 0 响铃 + 震动，后台通知；Exit 或 App 被关掉时暂停；不存进记录）。页面下面「上一次」= 同一个跑步变体最近一次完成的记录（时长、距离、平均速度、平均心率、速度和心率两条时间轴、「上次这个时候」）。Finish 后填每条速度 / 心率记录的时间段（分钟，默认到下一条为止；同类不重叠、不超过总时长；可跳过）→ `SpeedEntry/HeartEntry.fromSec/toSec`。
- **训练结束后的保存**：列出实际和计划不一样的动作（组数、次数、重量、时长、跑步速度），你选要存的；每个可「存为新变体」或「更新原变体」，数值按实际预填可改；这次的记录不变。然后可存成训练模板（名字、时长、开始时间、动作）。训练历史详情里也能「存为训练 / 存变体」。新建训练最上面是保存的训练，点一下在那天新加一个训练（不替换已有的）。
- **饮食模板**：今天和以前的日子「保存…」（单餐或整天，选哪些餐，默认已 Log 的，可改份量）；一周结束后「保存这一周」；饮食历史里也能存。快捷添加：单餐编辑 / ＋ 安排「用保存的单餐」、编辑整天「用保存的一天」、Diet 本周「用保存的一周」。那天 / 那餐已有安排时先确认「全部替换」，已 Log 的也取消 Log 再替换。只换餐，不改热量目标。
- **一周热量**：Mine → 目标的每日设定是一张周表（kcal、P、C、F），一次保存；等于总设定的那天不存单独设定。可「保存这一周为…」，保存过的周点「＋」套到正在看的周（先确认，7 天替换，不改总设定）。
- **模板管理**：Mine → 模板（训练 / 饮食：单餐、一天、一周 / 热量），可改、可删。数据：Health 数据库表 `templates(id, kind, payload)`，kind = session | meal | day | week | macroWeek；🗑 Clear 一起清。
- **删除 Prep**：Diet 只剩餐；数据库版本 5 删除冷冻备餐的两张表；家当结算的备餐生熟比用种子默认值。

