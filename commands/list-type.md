# `px list type`

按节点倍率类别分组列出节点。

## 语法

```powershell
px list type [-noUpdate] [-noTest]
```

## 类别代码

| 代码 | 类别 |
| --- | --- |
| `HIG` | 高倍率 |
| `NOL` | 正常倍率；无法识别倍率时默认归入此类 |
| `LOW` | 低倍率 |

## 示例

```powershell
px list type
px select LOW,1
```

## 相关主题

- [`list`](list.md)
- [`select`](select.md)
