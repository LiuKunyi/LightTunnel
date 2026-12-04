# `px current`

查看当前节点和当前订阅摘要。

## 语法

```powershell
px current [-noUpdate] [-noTest]
```

## 输出

显示当前模式、节点名称、节点延迟、当前订阅及剩余流量和重置/到期摘要。命令刷新当前订阅信息；`-noUpdate` 跳过刷新，`-noTest` 跳过延迟测试。

## 示例

```powershell
px current
px current -noUpdate -noTest
```

## 相关主题

- [`status`](status.md)
- [`spinfo`](spinfo.md)
