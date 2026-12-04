# App Store 审核沟通记录

> 与 App Store 审核团队的每次往来都记在这里：拒审原因、原因定位、Resolution Center 回复、App Review Information 备注、提交状态。
>
> 每次提审或回复后追加一节，最新的放在最上面。下面的英文文案都是可直接复制的最终版本。

## 记录列表

| 日期 | 版本 | 事项 | 结果 |
| --- | --- | --- | --- |
| 2026-12-04 | 1.0 (12) | 回应 4.0 拒审（iPad 适配） | 待提交，等 ICP 备案号可查 |
| 2026-11-30 | 1.0 (10) | Guideline 4 拒审 | 见下方第 1 次记录 |

---

### 2026-11-30 · 1.0 (10) 拒审：Guideline 4

#### 1. 拒审事实

| 项 | 内容 |
| --- | --- |
| 被拒版本 | 1.0 (10) |
| 拒审时间 | 2026-11-30 |
| 条款 | Guideline 4 — Design |
| 审核设备 | iPad Air 11-inch (M3) |
| 审核附件 | `Screenshot-1130-120949.png`（审核员现场截图，「记一笔」页面） |

审核员指出的具体现象（从其截图可复现）：

- 「今天 / 年月 / 星期」行的字号与金额几乎一样大
- 数字键盘明显过大
- 「记下」按钮被导航栏遮挡

#### 2. 原因定位

1.0 (10) 的 `TARGETED_DEVICE_FAMILY = 1`，包内 `UIDeviceFamily = [1]`。iPad 上以 **iPhone 兼容模式**运行，整个界面被系统等比放大填充屏幕，因此上述三处现象同时出现。不是布局 bug，而是「没有声明 iPad 支持」。

复现依据：同一张截图里界面宽度约 517pt、底部为 iPhone 标签栏，与原生 iPad 布局（顶部标签栏、内容 700pt 居中）明显不同。

#### 3. 修复内容（1.0 build 12）

| 改动 | 位置 |
| --- | --- |
| 声明 iPad 支持 | `TARGETED_DEVICE_FAMILY = "1,2"` |
| iPad 四个方向；iPhone 仅竖屏 | `Info.plist` 的 `UISupportedInterfaceOrientations~ipad` / `~iphone` |
| 内容宽度上限 700pt 居中 | `PageLayout.contentMaxWidth` + `.pageColumn()`，用于四个 tab 与所有二级页 |
| 接口改为标准端口 443 | `Info.plist` 的 `ServerBaseURL` |

验证：iPad Air 11（iPadOS 26.4 / 27.2）横竖屏、全屏与窗口化均检查过；四个 tab、记一笔、历史目标详情、弹层逐一走过。

#### 4. Resolution Center 回复文案

> 使用时整段复制；与 App Review Information 的备注保持口径一致。

```text
Hello,

Thank you for your message regarding version 1.0 (build 10) under Guideline 4. We understand the concern and agree with your assessment. We apologize for the experience you had during the review.

Cause

Our previous build declared iPhone as its only supported device family. On iPad the system therefore ran it in iPhone compatibility mode and scaled the entire interface up to fill the screen. That is why the date label appeared almost as large as the amount, why the number keypad looked oversized, and why the save button was partly covered. The app was not malfunctioning on iPad, but it clearly did not look or behave like an app designed for iPad — which is exactly what Guideline 4 protects against.

What we changed in build 12

- Native iPad support is now declared. Layouts render at their intended point sizes instead of being scaled, so text hierarchy and control sizes are correct.
- On iPad the app uses the native top tab bar, and page content is centered at a comfortable reading width while the background fills the screen. iPhone is unchanged.
- Every secondary screen was checked on iPad: recording an expense, category details, goals, trophies, settings, and the read-only history detail sheets. The record screen in particular keeps its date label, keypad and save button at their design sizes and clear of navigation elements.
- The layout adapts when the window is resized, and supports all four orientations on iPad. On iPhone the app remains portrait-only by design, since the interface is built for one-handed use.
- On the record screen shown in your screenshot, the date label, keypad and save button now keep their intended sizes and no longer overlap.

We also added iPad screenshots to the App Store version page so the result can be seen directly, and a note on iPad support in the App Review Information.

One clarification: on iPadOS 26 and later the app no longer forces full screen, because the system now lets people choose how apps open (full screen, windowed, or Stage Manager). Spendge respects that system setting and adapts to whatever size it is given.

Build 1.0 (12) has been submitted for review. We would be grateful if you could take another look. Please let us know if there is anything else we can clarify.

Best regards,
The Spendge Team
```

#### 5. App Review Information 备注文案

```text
Note on this submission: this build removes the in-app purchase included in the previous submission. Spendge is now a paid app: all features are available immediately after purchase, and there are no in-app purchases or subscriptions.

1. Screen recording
A screen recording captured on a physical iPhone running the latest iOS is attached to this message, starting from launching the app. It shows: first launch and privacy consent, the home screen, recording an expense by text, selecting a category, marking a "no spend" day, creating a goal, viewing trophies, and the settings screen including the iCloud sync toggle. This build contains no purchase flow.
The same recording is also available at: [https://youtu.be/Y0FeJ_rsV9Q]

2. App purpose and target audience
Spendge is a personal expense tracking app for individual users in China who want to understand where their money goes without keeping a spreadsheet. It records a single expense in a few seconds (typed or spoken), groups spending into everyday categories such as takeout, drinks and groceries, and turns goals such as "no milk tea this month" or "keep dining out under 300 CNY" into lightweight, non-punitive targets. The value is speed and low friction: a single record takes under five seconds, and missing a day never resets progress. All records stay on the device and the app works fully offline.

3. Setup and access
No account, login, or demo credentials are required. The app works immediately after install. All user data is stored on the device with SwiftData and, if the user enables it, synced through the user's own private iCloud (CloudKit). There is no server-side user account.

4. External services
- Apple iCloud / CloudKit: private database sync of the user's own records (user opt-in).
- api.orokio.com (our own server): device registration and download of the reference category list. It receives an anonymous device identifier, a random device secret generated on the device, app version, build number and the current category catalog version only. The secret is used solely to authenticate this device's own requests to our server; it is not tied to any account or personal information. No personal data, no financial data and no user content is sent.
- Tencent Bugly: crash reporting (only after the user consents to the privacy policy).

5. Regional differences
There are none. The app behaves identically in every region. The interface is in Simplified Chinese. The app is distributed as a paid download, and the App Store displays the price in the user's local currency.

6. Regulated industry / third-party material
Not applicable. The app does not provide financial services, advice, payments, lending, or trading. All category names, icons and copy are original; the app uses only Apple SF Symbols and system-provided assets.

This submission also adds native iPad support. iPad screenshots are attached on the App Store version page.
```

#### 6. 提交前的阻塞项

| 项 | 状态 |
| --- | --- |
| 构建 1.0 (12) 上传 | 2026-12-04 16:06 上传成功（App Store 分发签名） |
| iPhone 截图 1206×2622 | 已准备（`store-screenshots/iphone/`，不入库） |
| iPad 截图 2064×2752 | 已准备（`store-screenshots/ipad/`，不入库） |
| ICP 备案号 | 京ICP备2026084973号，2026-12-03 通过；**工信部查询库尚未同步**，ASC 暂填不进去 |

结论：待工信部可查到备案号后，填写 ASC 备案信息 → 连同 Resolution Center 回复一起提交审核。

---

---

## 模板（新增一条记录时照着填）

```markdown
### YYYY-MM-DD · 版本号 · 事项

#### 1. 事实
被拒条款 / 审核设备 / 附件截图 / 具体现象

#### 2. 原因定位
可复现的证据，不要写成猜测

#### 3. 修复内容
改了哪些文件、哪几处，验证了哪些场景

#### 4. Resolution Center 回复全文

#### 5. App Review Information 备注全文

#### 6. 提交前阻塞项
构建、截图、备案号等
```
