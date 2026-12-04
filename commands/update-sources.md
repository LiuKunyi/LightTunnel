# `px update sources`

直接更新 GeoIP 和 GeoSite 规则资源。

## 语法

```powershell
px update sources
```

## 说明

获取最新版规则资源并覆盖项目资源目录中的对应文件，不先检查是否已是最新。此命令不接受 `-noUpdate` 或 `-noTest`。

## 示例

```powershell
px update sources
```

## 相关主题

- [`update`](update.md)
- [`start`](start.md)
