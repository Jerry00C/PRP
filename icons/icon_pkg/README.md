# PRP — App 图标 & 大号小组件 设计交付包

在线设计稿：https://claude.ai/artifact/Mv982hZyRNVMCi4yQw7inZ
（`boards/*.png` 是静态效果图，`boards/*.html` 可在浏览器直接打开看，`source/` 是原始设计源文件，仅供参考。）

## 1. App 图标 —— 方案 A「双层菱形」（已选定）

| 文件 | 说明 |
|---|---|
| `app-icon-A-diamond.svg` | 浅色主图标（矢量源） |
| `app-icon-A-diamond-{1024,180,120}.png` | 浅色 PNG |
| `app-icon-A-diamond-dark.svg` / `-dark-{1024,180,120}.png` | iOS 深色模式图标 |

几何（1024 画布）：
- 底：`rect 1024×1024`, 圆角 rx 228（提交 App Store 时用**无圆角满版**，系统自动裁切；SVG 去掉 rx 即可）
- 外菱形：顶点 (512,200)(824,512)(512,824)(200,512)，只描边，stroke-width 64，round join
- 内菱形：顶点 (512,384)(640,512)(512,640)(384,512)，实心

| 部位 | 浅色 | 深色 |
|---|---|---|
| 底色 | `#536b4c` | `#1f2a24` |
| 外菱形描边 | `#e0e8ce` | `#a7bb8a` |
| 内菱形填充 | `#fffefa` | `#e0e8ce` |

iOS 需要的尺寸：Xcode 15+ 单尺寸 1024 即可（Any / Dark / Tinted 三张）。如需旧式全套：1024、180、120、167、152、87、80、60、58、40。Tinted 版本可用灰度：底透明、两层菱形白色。

## 2. 大号小组件（systemLarge）

效果图：`boards/Widget.png`（浅色）、`boards/WidgetDark.png`（深色）、`boards/HomeScreen.png`（主屏效果）、`boards/Moods.png`（5 种心情 × 浅/深）。
单卡细节：`boards/TrainWidget.png`、`boards/FinanceWidget.png`。

尺寸以 364×382 pt 设计（不同机型按 WidgetKit 实际尺寸自适应），从上到下三段：Train → Diet → Finance。

**上：Train 卡**（底色 = `card`）
- 标签 `TRAIN · 今天`（9pt，字距 1.6，lime 色，粗体）
- 今日 session 名称 + 类型/时长
- 3 个动作：名称 + `组 × 次 · 重量`（例：杠铃卧推 3 × 10 · 40 kg）
- 右上 `开始` 胶囊按钮（lime 底，btnInk 字）→ 深链进入该 session 的训练流程
- 今日无计划：显示「今天休息」，按钮改为「打开」

**中：Diet 卡**（底色 = `tile`，进度条轨道 = `bg`）
- 标签 `DIET · 今天`；右侧已记餐次（如「早 · 午 已记」，没记过显示「还没记录」）+ 今日热量 `1,420 / 2,650 kcal`
- 热量进度条（6pt 高，填充 = `bar`）
- 三列宏量：P / C / F 各显示 `已吃 / 目标 g` + 3pt 细进度条；超过目标时进度条满格
- 目标取当日设定（dayTargets），没有就用每日 macro 目标
- 点整卡 → 深链进入 Health 的今天饮食页

**下：Finance（钱袋）卡**（白底描边 `line`）
- 两个数字：`今天` 花费、`本周`（周一起）花费，按基础币种显示
- 最近 6 笔支出，2 列 × 3 行网格：分类缩写标签（餐/交/购/娱…）+ 名称 + 金额（非基础币种显示原币，如 -US$59）
- 点整卡 → 深链进入钱袋首页；点 ＋ 可选做「记一笔」深链

## 3. 心情配色（与 App 内心情同步）

字段顺序：bg, paper, ink, accent, lime, tile, line, muted；`card` 为 Train 卡底（浅/深）。

| mood | 模式 | bg | paper | ink | accent | lime | tile | line | muted |
|---|---|---|---|---|---|---|---|---|---|
| calm | 浅 | #fffefa | #fffefa | #34493e | #536b4c | #e0e8ce | #ecefe5 | #e4e7de | #5f6a5d |
| calm | 深 | #1c2520 | #eef2e8 | #eef2e8 | #536b4c | #e0e8ce | #28332c | #2f3d34 | #a9b4a8 |
| bright | 浅 | #fffdf7 | #fffdf7 | #65502e | #a6813b | #f0e2b9 | #f3ebd8 | #eee4ce | #76664a |
| bright | 深 | #231c11 | #f7efdc | #f7efdc | #a6813b | #f0e2b9 | #33291a | #3b3020 | #c2b393 |
| energy | 浅 | #fffaf6 | #fffaf6 | #774636 | #b46c4d | #f4d8c8 | #f8e6dc | #efded3 | #82604f |
| energy | 深 | #261813 | #fbeee6 | #fbeee6 | #b46c4d | #f4d8c8 | #36231b | #402a21 | #cbad9f |
| low | 浅 | #fbfcff | #fbfcff | #3b526d | #637e9d | #dce6f0 | #e7edf5 | #dee5ed | #566679 |
| low | 深 | #141c25 | #e9eff6 | #e9eff6 | #637e9d | #dce6f0 | #1f2a36 | #26323f | #a3b1c2 |
| quiet | 浅 | #fdfbff | #fdfbff | #57486b | #87729f | #e9dff2 | #eee8f4 | #e6deec | #6c5f7d |
| quiet | 深 | #1d1824 | #f2ecf8 | #f2ecf8 | #87729f | #e9dff2 | #2a2333 | #322a3c | #b9adc6 |

| mood | card 浅 | card 深 |
|---|---|---|
| calm | #536b4c | #34493e |
| bright | #65502e | #5a4627 |
| energy | #774636 | #6a3d2f |
| low | #3b526d | #34495f |
| quiet | #57486b | #4c3f5e |

规则：深色模式下 `paper` 取浅色的 paper；按钮字色 `btnInk` = 浅色的 ink；进度条颜色 `bar` = 浅色用 accent、深色用 lime。没有心情记录时用 calm。

## 4. 小组件需要的数据（App 写入共享 App Group，Widget 只读）

```json
{
  "mood": "calm",
  "train": { "date": "2026-11-22", "title": "胸 · 推", "type": "weight", "minutes": 45,
             "exercises": [{ "name": "杠铃卧推", "sets": "3 × 10 · 40 kg" }], "deeplink": "prp://health/session/<id>" },
  "diet": { "mealsLogged": ["breakfast", "lunch"], "mealsShort": ["早", "午"], "kcal": 1420, "kcalTarget": 2650,
            "protein": [112, 200], "carb": [150, 283], "fat": [41, 80], "deeplink": "prp://health/diet/today" },
  "finance": { "currency": "SGD", "today": 10.50, "week": 86.12,
               "recent": [{ "tag": "餐", "name": "海南鸡饭", "amount": -6.50, "currency": "SGD" }] },
  "updatedAt": "2026-11-22T09:00:00+08:00"
}
```

`mealsLogged` 是已 Log 的餐次 id（按餐次设置的顺序）；`mealsShort` 是小组件显示的缩写（内置餐次没改名时为 起 / 早 / 午 / 练前 / 练后 / 晚，改过名或自定义的取名称第一个字；2026-11-28 起写入，旧文件没有时按 id 换算）。

刷新时机：完成训练、记录/修改餐食、记账保存、心情变更、跨天（0 点）时由 App 调 `WidgetCenter.reloadAllTimelines()`；timeline 每天 0 点自动刷新一次「今天 / 本周」。
