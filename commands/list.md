# `px list`

列出当前订阅的节点。

## 语法

```powershell
px list [-noUpdate] [-noTest]
```

## 说明

默认按订阅顺序列出节点。命令刷新当前订阅；核心运行时默认测量节点延迟。核心未运行时仍可查看节点清单，但没有实时延迟。`-noTest` 隐藏测速和延迟输出。

## 示例

```powershell
px list
px list -noTest
px list -noUpdate
```

## 其他列表

- [`list order`](list-order.md)：订阅原始顺序。
- [`list country`](list-country.md)：按国家/地区分组。
- [`list type`](list-type.md)：按倍率分组。
- [`list delay`](list-delay.md)：按延迟排序。

## 相关主题

- [`select`](select.md)
- [节点选择指南](../guides/nodes.md)
