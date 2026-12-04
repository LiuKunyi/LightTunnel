# `px update sub`

更新一个或多个远程订阅。

## 语法

```powershell
px update sub
px update sub <序号[,序号...]|all>
```

## 参数

| 参数 | 说明 |
| --- | --- |
| 无 | 打开选择页；输入序号更新对应订阅，输入 `a` 更新全部。 |
| 序号列表 | 更新指定项目，例如 `1,3`。 |
| `all` | 更新全部远程订阅。 |

本地导入订阅不通过远程方式更新，会标记为跳过。选定的远程订阅会并行请求。更新优先通过 Mihomo 代理；代理更新失败后尝试直连。若主核心不可用或 provider 类型不兼容，会使用兼容回退流程。

## 示例

```powershell
px update sub
px update sub 1
px update sub 1,3
px update sub all
```

## 相关主题

- [`sub`](sub.md)
- [`sub-add`](sub-add.md)
- [更新订阅和程序资源](../guides/updates.md)
