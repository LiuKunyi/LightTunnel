# LightTunnel 概览

LightTunnel 将 Mihomo Core 包装成便携式 Windows 命令行工具。项目目录中保存程序、运行配置、规则资源、日志和订阅数据；PowerShell 脚本负责启动 Mihomo、调用本机 REST API 并管理交互操作。

## 主要功能

- 通过 Mihomo TUN 接管系统网络流量。
- 管理多个订阅，并为每个订阅保存独立信息与节点缓存。
- 按国家、节点类型或延迟查看节点；通过交互菜单或序号切换节点。
- 在规则、全局直连和全局代理模式之间切换。
- 查看节点延迟、订阅用量、重置时间、到期时间和服务商官网。
- 查看 Mihomo 日志并按等级筛选。
- 更新订阅、GeoIP/GeoSite 规则资源、Mihomo Core 和 Microsoft Edit。

默认规则配置将局域网/私有地址和匹配的中国大陆流量直连，其他未命中流量交给代理。实际行为以当前 `config\config.yaml`、`config\merge.yaml` 和订阅内容为准。

## 工作方式

`px` 是命令入口，最终由 `main.ps1` 执行管理操作。Mihomo 的控制 API 仅供本机脚本使用。启动 TUN 或修复残留路由时，Windows 可能通过 UAC 请求管理员权限；日常查询和节点选择通常不需要管理员权限。

LightTunnel 不常驻 PowerShell 管理进程。Mihomo 核心在代理运行期间作为独立进程工作；执行 `stop` 后脚本会停止核心并检查路由清理情况。

## 项目目录

| 路径 | 用途 |
| --- | --- |
| `main.ps1` | LightTunnel 主命令脚本 |
| `mihomo.exe` | Mihomo Core |
| `px.cmd`、PowerShell Profile | `px` 命令入口和由 `Install.ps1` 管理的 Tab 补全 |
| `Install.ps1` | 安装引导、PATH、Tab 补全和可选登录自启；随安装目录复制 |
| `Uninstall.ps1` | 交互式卸载并选择是否保留用户数据 |
| `config\config.yaml` | 基础 Mihomo 配置 |
| `config\merge.yaml` | 通用 Mihomo Merge 覆写 |
| `config\override.ps1` | 可选 PowerShell 脚本覆写 |
| `config\subscriptions.json` | 订阅目录、当前订阅及订阅信息（本地私有数据） |
| `config\nodes.yaml` | 本地导入节点数据（本地私有数据） |
| `data\` | GeoIP/GeoSite 等规则资源和 Mihomo 本地数据 |
| `runtime\` | 当前生成的配置、订阅缓存和临时运行文件 |
| `logs\` | Mihomo 与 LightTunnel 诊断日志 |

## 更新范围

`px update` 更新订阅并检查规则资源、Mihomo Core 和 Microsoft Edit。每月 15 日的自动检查在运行 `start` 时触发；如果错过检查日期，会在下次启动时补查。它不会启动常驻后台更新进程。

`px update` 使用 GitHub `version-info` 检查并在有新版时更新 LightTunnel 主程序与补全；月度静默更新不更新这两个组件。`px update lighttunnel`、`px update sources`、`px update mihomo` 会检查对应版本并在有新版时自动更新；在命令末尾加 `overwrite` 可跳过版本差异判断，直接执行最新版覆盖流程。

## 后续阅读

- [文档主页](index.md)
- [安装与快速入门](getting-started.md)
- [命令目录](commands.md)：按功能分节介绍命令及用法。
- [常用功能指南](guides/index.md)：按任务查看操作步骤。

