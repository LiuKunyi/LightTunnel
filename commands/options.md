# `-noUpdate` 和 `-noTest`

适用于带订阅更新或延迟测试的命令。两个开关可以同时使用。

## `-noUpdate`

跳过当前命令中的更新步骤，例如订阅刷新、启动时资源维护。

```powershell
px start -noUpdate
px current -noUpdate
```

## `-noTest`

跳过延迟测试或延迟显示；配置语法检查仍会执行。

```powershell
px list -noTest
px current -noTest
px test -noTest
```

`list delay` 和 `select auto` 必须测速，不接受 `-noTest`。`update` 及其子命令不接受这两个开关。

## 相关主题

- [`start`](start.md)
- [`list`](list.md)
- [`test`](test.md)
- [`update`](update.md)
