# 更新订阅和程序资源

## 订阅

`start`、`list`、`current` 等按命令行为刷新当前订阅；`sub` 刷新订阅列表；`update` 更新所有远程订阅。`select` 不刷新订阅。

```powershell
px update sub 1
px update sub 1,3
px update sub all
```

多项订阅并行请求。本机 Mihomo 可用时优先经代理更新；代理失败后对失败项尝试直连。主核心不可用或 provider 不兼容时使用兼容回退流程，本地导入项跳过。

## 规则资源和核心

```powershell
px update sources  # 直接下载并覆盖 GeoIP/GeoSite
px update mihomo   # 直接下载并覆盖 Mihomo Core
px update          # 更新订阅并检查资源和组件
```

`start` 每月检查规则资源、Mihomo Core 和 Microsoft Edit；错过检查日后，在下次启动时补查。`px update` 会额外读取 GitHub `version-info`，检查 LightTunnel 主程序与补全；`px update lighttunnel` 只检查这两个组件。月度静默更新不会更新 LightTunnel 文件。

## 相关主题

- [`update`](../commands.md)
- [`update sub`](../commands.md)
- [订阅管理](subscriptions.md)
