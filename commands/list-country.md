# `px list country`

按国家或地区分组列出节点。

## 语法

```powershell
px list country [-noUpdate] [-noTest]
```

## 说明

分组标题显示国家/地区名称和代码。国家代码来自当前订阅中识别出的节点，可用于 `select`。

## 示例

```powershell
px list country
px select TW,3
```

## 相关主题

- [`list`](list.md)
- [`select`](select.md)
