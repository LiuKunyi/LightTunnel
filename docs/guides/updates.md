# 更新订阅和程序资源

## 订阅

`start`、`list`、`current` 等按命令行为刷新当前订阅；`sub` 刷新订阅列表；`update` 更新所有远程订阅。`select` 不刷新订阅。

```powershell
px update sub 1  # 更新指定订阅或全部远程订阅。
px update sub "1,3"  # 更新订阅列表中的第 1 和第 3 项。
px update sub all  # 更新全部远程订阅。
```

多项订阅并行请求。本机 Mihomo 可用时优先经代理更新；代理失败后对失败项尝试直连。主核心不可用或 provider 不兼容时使用兼容回退流程，本地导入项跳过。

## 规则资源和核心

```powershell
px update sources  # 检查版本，并在有新版时自动更新 GeoIP 和 GeoSite。
px update sources overwrite  # 即使已经是最新版，也重新下载并覆盖 GeoIP 和 GeoSite 资源。
px update mihomo  # 检查版本，并在有新版时自动更新 Mihomo Core。
px update mihomo overwrite  # 即使已经是最新版，也重新下载并覆盖 Mihomo Core。
px update lighttunnel  # 检查版本，并在有新版时自动更新主程序和 Tab 补全。
px update lighttunnel overwrite  # 即使已经是最新版，也重新执行主程序和补全覆盖流程。
px update  # 更新全部远程订阅并检查程序和资源更新。
```

`start` 每月检查规则资源、Mihomo Core 和 Microsoft Edit；错过检查日后，在下次启动时补查。`px update` 会额外读取 GitHub `version-info`，检查 LightTunnel 主程序与补全。`px update lighttunnel`、`px update sources` 和 `px update mihomo` 都会检查版本，并在发现新版时自动下载和应用；追加 `overwrite` 会跳过版本差异判断，直接执行最新版覆盖流程。月度静默更新不会更新 LightTunnel 文件。

## 相关主题

- [`update`](../commands.md)
- [`update sub`](../commands.md)
- [订阅管理](subscriptions.md)
