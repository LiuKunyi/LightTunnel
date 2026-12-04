# `px spinfo-set`

手动设置当前订阅的服务商信息。

## 语法

```powershell
px spinfo-set auto
px spinfo-set reset <日期时间>,<周期天数>
px spinfo-set reset auto
px spinfo-set exp <日期时间|never|auto>
px spinfo-set website <网址|auto>
```

## 参数

| 参数 | 说明 |
| --- | --- |
| `reset` | 设置重置时间，必须提供周期天数，例如 `20260909,30`。 |
| `exp` | 设置到期时间；`never` 表示永不到期，`auto` 恢复自动识别。 |
| `website` | 设置官网地址；`auto` 恢复自动识别。 |
| `auto` | 恢复官网、重置和到期信息的自动识别。 |

日期格式为 `YYYYMMDD`、`YYYYMMDDHH`、`YYYYMMDDHHmm` 或 `YYYYMMDDHHmmss`。省略的时间部分默认为 `0`。重置周期按天计算，顺延日期不能超过到期时间。手动设置只作用于当前订阅。

## 示例

```powershell
px spinfo-set reset 20260909,30
px spinfo-set exp 20261213
px spinfo-set exp never
px spinfo-set website "https://provider.example"
px spinfo-set reset auto
```

设置 `never` 前需要确认。

## 相关主题

- [`spinfo`](spinfo.md)
- [订阅信息指南](../guides/provider-info.md)
