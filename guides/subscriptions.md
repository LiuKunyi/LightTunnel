# 管理订阅

## 添加

运行交互向导，按提示输入订阅链接和名称：

```powershell
px sub-add
```

也可以直接传入：

```powershell
px sub-add "https://subscription.example/path" "示例机场"
```

LightTunnel 会先下载并验证订阅，成功后再保存。订阅链接按敏感凭据处理；不要发布在截图、日志或公开仓库中。

## 更新和切换

`px sub` 先刷新订阅列表，再打开切换页面；`px sub 2` 直接选择列表中的第二项。切换前会尝试更新目标订阅，更新失败时可能使用本地缓存继续。

```powershell
px sub
px sub 2
px update sub 1
px update sub all
```

更新订阅的连接方式、并行行为和回退策略见[更新指南](updates.md)。`px select` 只切节点，不更新订阅。

## 删除

```powershell
px sub-remove
px sub-remove 2
```

删除前需要确认。删除正在使用的订阅时，会先切换到列表中的第一个其他订阅，再删除原项目。删除最后一个订阅后会提示添加新订阅。订阅相关本地缓存和用量数据会一并清理。

## 本地配置

```powershell
px import "D:\Profiles\profile.yaml" "本地配置"
```

本地导入项没有远程更新地址。使用 `px edit sub` 编辑订阅目录，`px edit sub 1` 编辑第一项原始节点文件。

## 相关主题

- [订阅命令目录](../commands.md#订阅和服务商信息)
- [编辑订阅文件](../commands/edit-sub.md)
- [订阅、节点与覆写](../subscriptions-and-overrides.md)
