# LightTunnel

LightTunnel 是面向 Windows 10/11 x64 的便携式 Mihomo 命令行管理工具。它使用 Mihomo Core 提供代理与 TUN 接管，通过 PowerShell 管理订阅、节点、分流模式和运行状态，不包含 GUI 或 Web 管理面板。

## 快速开始

1. 运行 `Install.ps1`。有同目录本地 CAB 时从 CAB 安装；没有 CAB 时从脚本所在项目目录安装。不会从 GitHub 下载。
2. 按提示输入安装目录。安装器随后设置当前用户 PATH 和 PowerShell Tab 补全，并询问是否设置登录自启。选择登录自启时，Windows 会请求一次管理员授权并创建登录任务；该任务只负责登录后启动。
3. 重新打开 PowerShell，执行 `px sub-add` 添加订阅；按提示输入订阅地址和名称。
4. 执行 `px start` 启动 Mihomo 与 TUN；需要时 Windows 会请求管理员权限。
5. 用 `px select` 切换节点，或用 `px stop` 停止并恢复网络。

可在 Windows“已安装的应用”中卸载，也可以运行安装目录中的 `Uninstall.ps1`。复制整个安装目录到另一台电脑后，主程序仍使用目录内配置；如需 `px` 命令、Tab 补全、登录自启或控制面板卸载登记，在新电脑重新运行 `Install.ps1` 完成本机设置。

尚未配置 `px` 时，可以在安装目录直接运行 `.\main.ps1 ?` 查看命令帮助。

## 文档

- [文档主页](docs/index.md)：按指南和命令浏览。
- [安装与快速入门](docs/getting-started.md)
- [命令目录](docs/commands.md)：每个命令链接到独立页面。
- [常用功能指南](docs/guides/index.md)：安装、订阅、节点、模式、更新与覆写。
- [故障排查](docs/troubleshooting.md)

## 重要说明

- `select` 只切换节点，不会刷新订阅。需要查看最新节点时先运行 `px list` 或 `px update sub`。
- 订阅地址和节点配置可能含有私人凭据。不要把 `config\subscriptions.json`、订阅缓存或实际订阅链接提交到公开仓库。
- Mihomo 内核、GeoIP/GeoSite 资源和 Microsoft Edit 可通过 `px update` 更新；LightTunnel 的 GitHub 自更新入口预留为 `px update lighttunnel`，待公开仓库和发行包格式确定后启用。

