# `px sub-add`

添加远程订阅。

## 语法

```powershell
px sub-add
px sub-add <订阅地址> <名称>
```

## 参数

| 参数 | 说明 |
| --- | --- |
| `订阅地址` | 服务商提供的 HTTP 或 HTTPS 订阅链接。 |
| `名称` | 本地显示名称，最多 22 个显示字符。 |

## 说明

不带参数时交互输入地址和名称。添加前会先获取并验证订阅；获取失败时不会保存。地址和节点配置可能包含凭据，请勿公开分享。

## 示例

```powershell
px sub-add
px sub-add "https://subscription.example/path" "示例机场"
```

## 相关主题

- [`sub`](sub.md)
- [`sub-remove`](sub-remove.md)
- [`import`](import.md)
- [订阅管理指南](../guides/subscriptions.md)
