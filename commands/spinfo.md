# `px spinfo`

查看当前订阅的详细服务商信息。

## 语法

```powershell
px spinfo [-noUpdate] [-noTest]
```

## 输出

显示服务商名称、官网、上传和下载流量、总流量与剩余流量，以及重置时间、到期时间和订阅更新时间。未提供的信息会依界面规则省略或显示为“服务商未提供”。

命令刷新当前订阅信息。`-noUpdate` 跳过刷新，`-noTest` 隐藏延迟信息。

## 示例

```powershell
px spinfo
px spinfo -noUpdate
```

## 相关主题

- [`current`](current.md)
- [`spinfo-set`](spinfo-set.md)
