# 编辑 Mihomo 覆写

## Merge 覆写

运行 `px edit merge` 编辑 `config\merge.yaml`。Merge 内容适用于生成的 Mihomo 配置，可用于维护规则、代理组等。跨订阅使用时避免依赖某个机场专有的组名。

```powershell
px edit merge  # 编辑通用 Mihomo Merge 覆写文件。
px test -NoTest  # 检查生成后的 Mihomo 配置语法。
```

基础配置位于 `config\config.yaml`，可运行 `px edit config` 编辑。基础配置定义 Mihomo 初始设置；Merge 文件用于追加通用覆写。

## PowerShell 脚本覆写

运行 `px edit script` 编辑 `config\override.ps1`。它是 PowerShell 脚本，不是 Clash Verge JavaScript。脚本接收 `$ConfigYaml`、`$ProxyGroupName` 和 `$SubscriptionName`，并返回完整 YAML 字符串。

```powershell
px edit script  # 编辑 PowerShell 覆写脚本。
px test -NoTest  # 检查生成后的 Mihomo 配置语法。
```

覆写错误会导致配置验证失败。改动后运行 `px test -NoTest` 验证。

## 编辑器

LightTunnel 优先使用项目目录中的 `edit.exe`，其次使用 PATH 中的 `edit.exe`，最后使用 Windows 记事本。

## 相关主题

- [`edit merge`](../commands.md)
- [`edit config`](../commands.md)
- [`edit script`](../commands.md)
- [`test`](../commands.md)
