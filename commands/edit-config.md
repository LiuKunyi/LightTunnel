# `px edit config`

编辑基础 Mihomo 配置文件。

## 语法

```powershell
px edit config
```

## 说明

打开 `config\config.yaml`。该文件是 LightTunnel 的基础配置；订阅节点和 Merge 覆写会在运行配置生成时合并进去。修改后运行 `px check` 验证配置语法。

## 示例

```powershell
px edit config
px check
```

## 相关主题

- [`edit merge`](edit-merge.md)
- [`check`](check.md)
- [编辑 Mihomo 覆写](../guides/overrides.md)
