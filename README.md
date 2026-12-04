# LightTunnel

LightTunnel 是面向 Windows 10/11 x64 的便携式轻量化 Mihomo 命令行管理工具。它使用 Mihomo Core 提供代理与 TUN 接管，通过 PowerShell 管理订阅、节点、分流模式和运行状态。

## 快速开始

1. 解压发行压缩包；其中应有 `Install.ps1` 和 `Sources.cab`。运行 `Install.ps1`，它会从同目录的 CAB 安装。
2. 按提示输入安装目录。安装器随后设置当前用户 PATH 和 PowerShell Tab 补全，并询问是否设置登录自启。选择登录自启时，Windows 会请求一次管理员授权并创建登录任务；该任务只负责登录后启动。
3. 重新打开 PowerShell，执行 `px sub-add` 添加订阅；按提示输入订阅地址和名称。
4. 执行 `px start` 启动 Mihomo 与 TUN；需要时 Windows 会请求管理员权限。
5. 用 `px select` 切换节点，或用 `px stop` 停止并恢复网络。

可在 Windows“已安装的应用”中卸载，也可以运行安装目录中的 `Uninstall.ps1`。复制整个安装目录到另一台电脑后，主程序仍使用目录内配置；如需 `px` 命令、Tab 补全、登录自启或控制面板卸载登记，在新电脑重新运行 `Install.ps1` 完成本机设置。

尚未配置 `px` 时，可以在安装目录直接运行 `.\main.ps1 ?` 查看命令帮助。

## 文档

- [文档主页](docs/index.md)：按指南和命令浏览。
- [安装与快速入门](docs/getting-started.md)
- [命令参考](docs/commands.md)：按功能分节介绍命令及用法。
- [常用功能指南](docs/guides/index.md)：安装、订阅、节点、模式、更新与覆写。
- [故障排查](docs/troubleshooting.md)

