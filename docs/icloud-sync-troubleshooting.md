# iCloud 同步失败排查（2026-12-04 ~ 12-05）

> 现象：TestFlight 1.0 (12) 每次启动提示「部分数据同步失败」，卸载重装后首次可能成功但数据不全，杀掉重开必失败。
> 结论：**Production 环境缺少 `CD_GoalAchievement` Record Type**，Development 有、未部署到 Production，导致 CloudKit 每次整批导出被拒。部署后恢复。

## 1. 错误链

客户端日志（App 内 `sync_failed`）与 Console：

```
sync_failed code=ck2 phase=import underlying=1011
CKErrorDomain Code=2 (partialFailure)
  └─ CKInternalErrorDomain 1011
     └─ partialErrors: key = CKRecordZoneID(com.apple.coredata.cloudkit.zone)
                      subcode = 21 (changeTokenExpired)
```

服务端日志（CloudKit Dashboard → Logs）：

```
operationType: RecordSave
zone: com.apple.coredata.cloudkit.zone
overallStatus: USER_ERROR
error: BAD_REQUEST
returnedRecordTypes: "_pcs_data"
```

关键：**服务端说 `RecordSave BAD_REQUEST`，客户端却报 `changeTokenExpired`**。客户端错误码具有误导性，真正的失败在写入阶段。

## 2. 定位过程（走过的弯路也记下来）

| 尝试 | 结果 | 教训 |
| --- | --- | --- |
| 看 Console `CKPartialErrors` | `<private>`，脱敏 | 系统日志拿不到记录级明细 |
| `log config --mode private_data:on` | 新 macOS 已移除该参数 | 此路不通 |
| CloudKit Dashboard → Records | `Field 'recordName' is not marked queryable` | Dashboard 查询依赖 recordName 索引 |
| 开 recordName 索引 | 未采用 | 改生产 schema，风险大于收益 |
| Debug 包开发者页 | 只改本地，与云端无关 | 环境不对 |
| Release + 开发者页打进去 | 需要 `-DSPENDGE_CLOUD_REPAIR` 编译标记 | 临时方案，验完要撤 |
| 用 Web Services 直接改云端 | **可行** | 需要 API Token + Web Auth Token |

### 有效的诊断路径

用 CloudKit Web Services 查询，关键点：

1. **不能查 `_pcs_data`**（系统类型，`ACCESS_DENIED`）
2. **不能空查询**（`recordName` 无索引），必须带 `filterBy` 用一个 Queryable 字段
3. **写操作必须带 `zoneID`**，否则默认打到 `_defaultZone`，返回成功但实际没改
4. **delete/update 必须带 `recordChangeTag`**（乐观锁）
5. **Web Auth Token 是一次性的**，每次响应通过 `X-Apple-CloudKit-Web-Auth-Token` header 轮换，必须保存新 token

可用的查询示例：

```json
{
  "query": {
    "recordType": "CD_Goal",
    "filterBy": [{
      "fieldName": "CD_periodRawValue",
      "comparator": "EQUALS",
      "fieldValue": { "value": "month", "type": "STRING" }
    }]
  },
  "zoneWide": true
}
```

## 3. 真正的根因

在 CloudKit Dashboard → Schema → **Export Schema**，分别导出 Development 与 Production 的 `.ckdb` 文件后 diff：

```diff
119,142d118
<     RECORD TYPE CD_GoalAchievement (
<         CD_achieved, CD_createdAt, CD_currentValue, CD_entityName,
<         CD_goalID, CD_id, CD_kindRawValue, CD_periodRawValue,
<         CD_periodStart, CD_targetValue, CD_title, CD_unitRawValue, ...
<     );
```

**Production 缺少 `CD_GoalAchievement`。** `NSPersistentCloudKitContainer` 导出时会写所有模型，写不到 `GoalAchievement` 就让整批 `RecordSave` 返回 `BAD_REQUEST`，连带账单、目标都推不上去，云端一直是空的。

为什么重装后首次「成功」：首次同步只建立了 zone 与账本，模型数据在后续批次才尝试写入，那时才失败。

## 4. 修复

Dashboard → 环境选 **Development** → **Deploy Schema Changes**：

```
Create   CD_GoalAchievement (type)
Create   31 indexes for CD_GoalAchievement
Modify   _world / _icloud / _creator roles
```

全部是新增，不修改、不删除任何现有结构，安全。部署后重开 App，同步恢复正常，8 个目标、44 笔账单全部回到云端。

## 5. 顺带修掉的代码问题

`BackupService.restore` 现在会做旧数据规范化（Release 代码，正式功能）：

- `Goal.periodStart` 为 nil → 按 `createdAt` 推算所在月 1 号
- `Goal.kindRawValue` 非法（如早期废弃的 `categorySum`）→ 跳过该条，不再错误映射成 `countLimit`
- `ledgerID` 为 nil → 默认账本（原本已有）

## 6. 给以后排查的检查清单

1. 先区分是 **读失败（import）** 还是 **写失败（export / RecordSave）**
2. 服务端 Dashboard Logs 的 `returnedRecordTypes` 会指出出问题的记录类型
3. **导出两份 `.ckdb` 做 diff**，这是最快发现「两边 schema 不一致」的方法
4. 客户端 `changeTokenExpired` 未必是 token 问题，可能只是被写入失败连带的表象
5. 用 Web Services 操作云端时：带 `zoneID`、带 `recordChangeTag`、保存轮换的 token

## 7. 已作废的临时改动

- `SPENDGE_CLOUD_REPAIR` 编译标记与开发者页里的云端检查按钮：已全部还原，工作区干净
- 曾用 `devicectl install` 直接装包排查，**该命令会卸载重装、清掉本地现场**，以后排查同步问题不要这么做
