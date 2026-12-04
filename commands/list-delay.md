# `px list delay`

按测速延迟从低到高列出节点。

## 语法

```powershell
px list delay [-noUpdate]
```

## 说明

此视图必须测速，不能与 `-noTest` 同用。延迟相同时保留节点在订阅中的先后顺序。需要 Mihomo 正在运行；未运行时使用 `px list` 查看节点顺序。

## 示例

```powershell
px list delay
```

## 相关主题

- [`list`](list.md)
- [`select auto`](select.md)
