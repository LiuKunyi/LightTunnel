# `px update`

更新订阅并检查程序资源。

## 语法

```powershell
px update
```

## 说明

更新所有远程订阅，然后检查 GeoIP/GeoSite 规则资源、Mihomo Core 和 Microsoft Edit 是否需要更新。各项状态按类别单独显示；本地导入订阅跳过。

此命令不接受 `-noUpdate` 或 `-noTest`。如需单独更新某一类别，请使用 `update sub`、`update sources` 或 `update mihomo`。

## 示例

```powershell
px update
```

## 相关主题

- [`update sub`](update-sub.md)
- [`update sources`](update-sources.md)
- [`update mihomo`](update-mihomo.md)
- [更新订阅和程序资源](../guides/updates.md)
