# `px edit script`

编辑 LightTunnel PowerShell 覆写脚本。

## 语法

```powershell
px edit script
```

## 说明

打开 `config\override.ps1`。这是 PowerShell 脚本，不是 Clash Verge JavaScript。脚本接收 `$ConfigYaml`、`$ProxyGroupName` 和 `$SubscriptionName`，并返回完整 YAML 字符串。

编辑器按顺序查找项目目录中的 `edit.exe`、系统 PATH 中的 `edit.exe`，最后使用 `notepad.exe`。脚本错误会使配置检查失败。

## 示例

```powershell
px edit script
px check
```

## 相关主题

- [`check`](check.md)
- [`edit merge`](edit-merge.md)
- [编辑 Mihomo 覆写](../guides/overrides.md)
