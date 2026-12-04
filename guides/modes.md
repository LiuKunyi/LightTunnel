# 模式与 TUN

LightTunnel 使用 Mihomo TUN 接管系统流量。`px start` 启动核心并启用 TUN；`px stop` 关闭核心并检查路由恢复。启停 TUN 或处理系统路由时，Windows 可能请求管理员授权。

## 切换流量模式

| 命令 | 模式 | 用途 |
| --- | --- | --- |
| `px ru` | 规则 | 按规则选择直连或代理。 |
| `px di` | 全局直连 | 所有流量直连。 |
| `px go` | 全局代理 | 所有流量交给代理。 |

核心运行时更改立即生效；核心停止时会保存为下次启动使用的模式。用 `px current` 查看当前模式。

## 网络恢复

若 Mihomo 异常退出后网络路由未恢复，先运行 `px stop`，再运行 `px recover`。`recover` 清理符合条件的遗留 Mihomo 默认路由并刷新 DNS，不会启动代理，也不验证互联网连通性。

## 相关主题

- [`start`](../commands/start.md)
- [`stop`](../commands/stop.md)
- [`recover`](../commands/recover.md)
- [故障排查](../troubleshooting.md#tun-启动后网络异常)
