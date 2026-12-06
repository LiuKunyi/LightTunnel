# 列出和选择节点

## 查看节点

```powershell
px list  # 按订阅顺序列出节点。
px list country  # 按国家和地区分组列出节点。
px list type  # 按高、正常、低倍率分组列出节点。
px list delay  # 测速并按延迟从低到高列出节点。
```

核心运行时默认显示测得的延迟；`px list -noTest` 省略测速。`list delay` 必须测速。核心未运行时可查看节点清单，但没有实时延迟。

## 切换节点

```powershell
px select  # 打开交互页选择国家、类型和节点。
px select 5  # 切换到默认节点列表中的第 5 个节点。
px select "TW,3"  # 切换到台湾分组中的第 3 个节点。
px select "LOW,1"  # 切换到低倍率分组中的第 1 个节点。
px select auto  # 测速并切换到延迟最低的节点。
```

倍率代码：`HIG` 高倍率、`NOL` 正常倍率、`LOW` 低倍率。未识别倍率的节点归入正常类。`auto` 需要 Mihomo 正在运行；普通交互选择不会刷新订阅。

核心停止时选择节点会保存偏好，在下一次启动时应用。`select` 不更新订阅；需要新节点时运行 `px list` 或 `px update sub`。

## 相关主题

- [节点命令目录](../commands.md#节点和运行模式)
- [订阅管理](subscriptions.md)
- [`select`](../commands.md)
