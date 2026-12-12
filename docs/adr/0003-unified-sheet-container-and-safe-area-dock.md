---
status: accepted
---

# 统一全应用弹窗容器、高度分级与底部安全区吸附操作栏

FeelGood 此前各弹层（记录感受、补记午睡、补记测量、日期选择、版本更新）各自为战：部分页面沿用系统默认 `Form`/`List` 灰底，与「静谧温润视觉体系（`FGTheme.canvas` + `FGCard`）」割裂；部分弹层硬编码 `.presentationDetents([.medium])` 并漏掉拖拽条；底部操作按钮有的在顶部与底部重复出现，有的直接堆在 `VStack` 内缺乏底部安全区适配，或使用 `.ultraThinMaterial` 产生生硬横切线。

我们决定在 `App/DesignSystem.swift` 建立全应用唯一的弹窗容器族（`FGSheetContainer`、`FGSheetPrimaryButton`、`FGSheetSecondaryButton`），并统一应用到全部新旧弹层：

1. **统一视觉画布与顶栏极简原则**：全部弹窗采用 `FGTheme.canvas` 画布与 `FGCard` 卡片分组，统一 `.presentationCornerRadius(30)` 与 `.presentationDragIndicator(.visible)`；顶栏仅保留标题与右上角单个圆形浅底关闭钮（`xmark`），不再在顶栏重复放置主提交「保存」按钮。
2. **底部安全区吸附操作栏（Bottom Action Dock）**：通过 `.safeAreaInset(edge: .bottom, spacing: 0)` 固定主操作区，底栏背景向上柔和渐变融入画布、向下 `.ignoresSafeArea(edges: .bottom)` 自然覆盖 Home Indicator 安全区，消除硬切线；主操作采用整宽 52pt 连续圆角按钮，次操作居中排于主按钮下方，兼顾单手拇指可达、小屏与大字号可读性；带输入的弹窗启用 `.scrollDismissesKeyboard(.interactively)` 且底栏随键盘上浮直达保存。
3. **三类分级高度与防下滑误关**：
   - **紧凑确认型**（主动测压、补记测量、补记午睡）：依据内容高度自适应 detent（保底防裁切、支持上拉至 `.large`）。
   - **舒适编辑/浏览型**（记录感受、判断依据详情、提醒设置、日期选择、版本更新）：默认中高比例（`.fraction(0.72)`）并支持上拉至 `.large`。
   - **防误关保护**：呼吸/波纹练习进行中或表单已有未保存修改时开启 `interactiveDismissDisabled(true)`，须经明确按钮退出。

## Considered Options

- **仅规范新增压力弹窗，保留旧弹窗系统 `Form`/`List`**：改动小但全应用体验割裂，旧高频入口「记录感受」与「补记午睡」仍存在底部安全区与按钮重复问题。
- **底部悬浮液态玻璃胶囊（`fgLiquidGlass`）**：视觉较轻盈，但在长表单和输入键盘场景下易遮挡底部最后一行内容，且在「降低透明度」与浅深双模式下层次管理更复杂。

## Consequences

- 全应用所有弹层拥有一致的圆角、呼吸留白、顶栏关闭手感、底部安全区覆盖与键盘避让行为。
- 后续新增任何弹层均应复用 `FGSheetContainer`，不再单独手写默认 `Form`/`List` 或硬编码 `.medium` 高度。
