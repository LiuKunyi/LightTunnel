# `px sub`

查看订阅列表并切换当前订阅。

## 语法

```powershell
px sub
px sub <序号>
```

## 说明

不带序号时先刷新订阅列表，再打开交互选择页。输入序号切换，按 `Ctrl+C` 取消。带序号时直接选择对应项目；切换流程会先尝试更新目标订阅，更新失败时可使用已有缓存继续。

## 示例

```powershell
px sub
px sub 2
```

## 相关主题

- [`sub-add`](sub-add.md)
- [`sub-remove`](sub-remove.md)
- [`update sub`](update-sub.md)
- [订阅管理指南](../guides/subscriptions.md)
