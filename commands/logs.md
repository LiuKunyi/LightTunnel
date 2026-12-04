# `px logs`

打开 Mihomo 日志查看页面。

## 语法

```powershell
px logs
px logs <等级1,等级2,...>
```

## 参数

可用等级为 `debug`、`info`、`warning` 和 `error`。不指定等级时显示全部可用日志。

## 示例

```powershell
px logs
px logs warning,error
```

日志等级受 Mihomo 的 `log-level` 配置限制。页面支持方向键、`PageUp`/`PageDown`、`Home`/`End`；按 `Ctrl+S` 暂停、`Ctrl+Q` 恢复、`Ctrl+C` 返回。

## 相关主题

- [故障排查](../troubleshooting.md)
