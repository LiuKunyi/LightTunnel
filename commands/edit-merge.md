# `px edit merge`

编辑通用 Mihomo Merge 覆写。

## 语法

```powershell
px edit merge
```

## 说明

打开 `config\merge.yaml`。在此维护跨订阅适用的 Mihomo 配置覆写。通用规则和组配置应避免依赖单一机场的固定代理组名称。

## 示例

```powershell
px edit merge
px check
```

保存后运行 `px check` 验证生成配置。

## 相关主题

- [`check`](check.md)
- [`edit script`](edit-script.md)
- [编辑 Mihomo 覆写](../guides/overrides.md)
