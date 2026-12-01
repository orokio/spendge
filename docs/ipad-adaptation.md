# iPad 适配方案

> 起因：2026-11-30 的审核（1.0 build 10）在 iPad Air 11-inch (M3) 上被 4.0 Design 拒绝，理由为「未针对所有屏幕尺寸优化」。本文记录现状证据、改动清单与待定决策，实际动工前先确认。

## 1. 现状

App 当前是 **iPhone-only**：

| 证据 | 值 |
| --- | --- |
| `project.pbxproj` 的 Spendge target（Debug / Release） | `TARGETED_DEVICE_FAMILY = 1` |
| `project.pbxproj` 的 SpendgeTests target | `"1,2"`（测试 target，不进包） |
| 1.0(10) 归档产物 `Spendge.app/Info.plist` | `UIDeviceFamily = [1]` |

iPad 上并不是「被拉伸」，而是以 **iPhone 兼容模式**运行：一个居中的 iPhone 尺寸窗口，外面是背景。审核员按 4.0 判为未适配。

ASC 的截屏分组里出现「iPad 13 英寸」，**不能**作为支持 iPad 的依据 —— 同一列表里还有 Apple Watch（工程内没有任何 watchOS target），说明它是通用设备清单。

## 2. 目标

- iPad 上全屏运行，内容为居中的单栏，看起来是设计选择而非被放大
- iPhone 现有布局不受影响
- 支持横竖屏，四个 tab 与所有二级页都可用

## 3. 改动清单

### 3.1 必须改

| # | 位置 | 改动 |
| --- | --- | --- |
| 1 | `project.pbxproj`（Debug / Release 两处，约 418 / 471 行） | `TARGETED_DEVICE_FAMILY` 由 `1` 改为 `"1,2"` |
| 2 | `Info.plist` | 新增 `UISupportedInterfaceOrientations~ipad`（四个方向）；新增 `UIRequiresFullScreen = true` |
| 3 | `PageLayout.swift` | 新增 `contentMaxWidth = 700` 与 `.pageColumn()` 修饰符 |
| 4 | 五个入口应用 `.pageColumn()` | `TodayView`、`ReviewView`、`GoalView`、`SettingsView`、`SecondaryPage` |

`SecondaryPage` 一处即可覆盖：奖杯墙、分类详情、记录页、编辑页、开发者面板、最近删除。

### 3.2 连带需要处理的

| # | 问题 | 说明 |
| --- | --- | --- |
| 5 | TabView 变成顶部标签栏 | iPadOS 18 起 `TabView` 在 iPad 上浮到顶部，现有 `tabBarClearance = 110` 的底部留白会变成空洞；按水平尺寸类调整 |
| 6 | 记录页横屏 | `RecordPage` 为固定两列 + 数字键盘 + 系统键盘，横屏可用高度约 700pt，需要允许滚动或压缩间距 |
| 7 | 弹层尺寸 | `BudgetEditorSheet`、`PeriodPickerSheet`、隐私页、分享面板在 iPad 上为 form sheet，需要逐个确认内容不被裁切 |
| 8 | 悬浮控件位置 | 记一笔 FAB、首页右上角隐藏入口，需要跟随内容列，不能贴屏幕右缘 |
| 9 | 横屏复查 | 图表、饼图、目标卡片均按 390pt 宽设计，横屏 1194×834 需要逐页过一遍 |

### 3.3 交付

- iPad 13 英寸模拟器截图（ASC 要求一组即可，建议 3–4 张）
- 构建号 → 11，重新 Archive 提审；备注与录屏不需要重做
- 提审后在 App Store Connect 确认「支持的设备」变为 iPhone + iPad

## 4. 待定决策

### A. 是否支持分屏（Split View / Slide Over）

- 建议：`UIRequiresFullScreen = true`，先不支持分屏
- 原因：分屏最窄约 320pt，记录页的固定两列布局在该宽度下会崩
- 以后要做分屏，需要先重做记录页的窄宽布局

### B. 内容呈现方式

- **方案一（建议）**：居中单栏，宽度上限 700pt。改动集中在 5 个入口，一天内可完成
- **方案二**：iPad 双栏（左列表 / 右详情）。体验更好，但等于重做四个页面，建议留到 1.1

## 5. 验证方式

1. 先完成 3.1（工程设置 + 宽度上限）
2. 在 `iPad Air 11-inch (M4)` 与 `iPad Pro 13-inch (M5)` 模拟器上各截一张
3. 按实际效果决定 3.2 的具体做法
4. iPhone 上回归一遍四个 tab 与记录页，确认宽度上限不影响手机

## 6. 参考

- 审核记录：Review date 2026-11-30，Submission 5158cfc7-…，Version 1.0 (10)，Device iPad Air 11-inch (M3)
- 相关文档：`docs/dev-plan.md`（发版顺序）、`docs/release-checklist.md`（提审清单）
