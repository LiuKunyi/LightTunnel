# `px list order`

按订阅中节点的原始顺序列出节点。

## 语法

```powershell
px list order [-noUpdate] [-noTest]
```

## 说明

这是 `px list` 的默认排列方式。节点序号可与 `px select <序号>` 配合使用。核心运行时会测量延迟；使用 `-noTest` 可省略测速。

## 示例

```powershell
px list order
px select 5
```

## 相关主题

- [`list`](list.md)
- [`select`](select.md)
