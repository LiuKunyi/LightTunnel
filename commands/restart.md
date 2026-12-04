# `px restart`

停止 Mihomo 后重新启动。

## 语法

```powershell
px restart [-noUpdate] [-noTest]
```

## 说明

按停止、启动的顺序重启核心和 TUN。默认启动阶段会更新当前订阅；`-noUpdate` 跳过本次更新。

## 示例

```powershell
px restart
px restart -noUpdate
```

## 相关主题

- [`start`](start.md)
- [`stop`](stop.md)
- [`-noUpdate` 和 `-noTest`](options.md)
