# 服务商用量和期限

`px current` 显示节点和当前订阅摘要；`px spinfo` 显示当前订阅的详细服务商信息，包括流量、重置/到期时间和官网。

```powershell
px current  # 查看当前模式、节点延迟和订阅摘要。
px spinfo  # 查看当前订阅的用量、期限和官网信息。
```

信息优先从订阅响应头、订阅文本和节点备注中识别。服务商未提供的信息可能省略或标为“服务商未提供”。需要时可对当前订阅手动设置：

```powershell
px spinfo-set reset "20260909,30"  # 设置重置日期，并按 30 天周期顺延。
px spinfo-set exp 20261213  # 设置当前订阅的到期日期。
px spinfo-set exp never  # 将当前订阅设为永不到期。
px spinfo-set website "https://provider.example"  # 设置当前订阅的服务商官网。
```

日期采用 `YYYYMMDD[HH[mm[ss]]]`；重置时间需要附加逗号和周期天数。所有设置按订阅分别保存。输入 `auto` 可恢复自动识别。

## 相关主题

- [`current`](../commands.md)
- [`spinfo`](../commands.md)
- [`spinfo-set`](../commands.md)
