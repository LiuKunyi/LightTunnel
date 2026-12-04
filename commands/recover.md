# `px recover`

检查并清理 Mihomo 遗留的网络路由。

## 语法

```powershell
px recover
```

## 说明

用于 Mihomo 意外退出后网络异常的情况。命令检查 LightTunnel 的遗留默认路由、清理符合条件的路由并刷新 DNS 缓存。它不会启动 Mihomo，也不验证网站连通性。

## 示例

```powershell
px recover
```

## 相关主题

- [`stop`](stop.md)
- [TUN 网络故障排查](../troubleshooting.md#tun-启动后网络异常)
