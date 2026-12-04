# `px start`

启动 Mihomo Core 并启用 TUN。

## 语法

```powershell
px start [-noUpdate] [-noTest]
```

## 说明

启动时更新当前订阅并准备运行配置。若没有订阅，会先进入添加订阅流程。在线更新失败时，如果本机有可用节点缓存，启动流程会尝试使用缓存。启用 TUN 需要管理员权限时，Windows 会显示 UAC。

每月资源检查也在 `start` 时执行；错过检查日后会在下次启动时补查。`-noUpdate` 跳过本次更新和资源维护。

## 示例

```powershell
px start
px start -noUpdate
```

## 相关主题

- [安装与快速入门](../getting-started.md)
- [`stop`](stop.md)
- [`-noUpdate` 和 `-noTest`](options.md)
