# 列出和选择节点

## 查看节点

```powershell
px list          # 按订阅顺序列出
px list country  # 按国家/地区分组
px list type     # 按倍率分组
px list delay    # 按延迟排序
```

核心运行时默认显示测得的延迟；`px list -noTest` 省略测速。`list delay` 必须测速。核心未运行时可查看节点清单，但没有实时延迟。

## 切换节点

```powershell
px select        # 交互选择
px select 5      # 选择默认列表第 5 项
px select TW,3   # 选择第 3 个台湾节点
px select LOW,1  # 选择第 1 个低倍率节点
px select auto   # 测速后选择延迟最低的节点
```

倍率代码：`HIG` 高倍率、`NOL` 正常倍率、`LOW` 低倍率。未识别倍率的节点归入正常类。`auto` 需要 Mihomo 正在运行；普通交互选择不会刷新订阅。

核心停止时选择节点会保存偏好，在下一次启动时应用。`select` 不更新订阅；需要新节点时运行 `px list` 或 `px update sub`。

## 相关主题

- [节点命令目录](../commands.md#节点和运行模式)
- [订阅管理](subscriptions.md)
- [`select`](../commands/select.md)
