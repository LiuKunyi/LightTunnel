# `px import`

从本地文件导入 Mihomo/Clash YAML 配置。

## 语法

```powershell
px import
px import <文件路径> <名称>
```

## 参数

| 参数 | 说明 |
| --- | --- |
| `文件路径` | 本地 Mihomo/Clash YAML 文件。 |
| `名称` | 导入项名称，最多 22 个显示字符。 |

## 说明

不带参数时交互输入路径和名称。导入文件会复制到项目目录，作为本地订阅管理。它没有远程链接，无法通过订阅更新命令刷新。

## 示例

```powershell
px import
px import "D:\Profiles\profile.yaml" "本地配置"
```

## 相关主题

- [`sub-add`](sub-add.md)
- [`update sub`](update-sub.md)
- [编辑订阅文件](edit-sub.md)
