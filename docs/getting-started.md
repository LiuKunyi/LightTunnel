# 安装与快速入门

本指南介绍如何在 Windows 10/11 x64 上设置 LightTunnel，并完成首次启动。

## 先决条件

- Windows 10 或 Windows 11 x64。
- Windows PowerShell 5.1（系统自带）。
- 可用的 Mihomo 订阅地址，或本地 Mihomo/Clash YAML 文件。
- 启动 TUN 时可接受 Windows UAC 管理员权限请求。

发行压缩包应包含 `Install.ps1` 和 `Sources.cab`。运行 `Install.ps1` 后确认安装目录，默认是 `%ProgramFiles%\LightTunnel`；安装器从同目录 CAB 解压。首次安装缺少 CAB 时会立即报错。安装后不要单独移动或删除 `main.ps1`、`mihomo.exe`、`config`、`data` 等文件。

## 安装与设置 `px` 命令

在项目目录打开 PowerShell，运行：

```powershell
.\Install.ps1  # 启动安装向导并配置 LightTunnel。
```

按提示确认安装目录。脚本会要求明确回答是否把安装目录加入当前 Windows 用户的 PATH 并启用 `px` Tab 补全，以及是否设置登录后自动启动 TUN；空回车会要求重新输入。选择启用后会显示对应的完成提示。权限不足时会请求一次 UAC；同一次安装流程会复用已提升权限，不会为登录任务再次请求。登录任务以隐藏窗口运行。完成后关闭并重新打开 PowerShell。

安装目录可整体复制到 U 盘或另一台电脑，主程序会继续从目录内读取配置。`px`、Tab 补全和登录自启是每台 Windows 的本机设置；换电脑后运行目录内的 `Install.ps1` 即可配置。安装器会复用当前目录，不会询问安装路径，也不会创建控制面板卸载登记。卸载时运行 `Uninstall.ps1`。

## 添加订阅

运行交互式添加：

```powershell
px sub-add  # 交互添加并验证远程订阅。
```

按提示输入订阅地址和订阅名称。地址会以明文输入和保存在本机配置中；不要将其贴入公开问题、截图或 GitHub 文件。

也可以直接传入地址和名称：

```powershell
px sub-add "https://subscription.example/path" "示例机场"  # 添加指定订阅地址并设置名称。
```

名称最多 22 个显示字符。添加远程订阅时，LightTunnel 会先获取并验证节点，再保存订阅。

如果已有本地 YAML 文件，可导入：

```powershell
px import "D:\Profiles\profile.yaml" "本地配置"  # 导入本地 YAML 文件并设置名称。
```

## 启动与节点选择

启动 Mihomo 和 TUN：

```powershell
px start  # 启动 Mihomo 和 TUN。
```

按提示完成 UAC 授权。启动期间 LightTunnel 会准备配置并尝试更新当前订阅；在线更新失败时，如果本地已有可用缓存，仍可使用缓存继续启动。第一次没有订阅时，`start` 会先进入添加订阅流程。

列出节点并查看延迟：

```powershell
px list  # 按订阅顺序列出节点。
```

切换节点：

```powershell
px select  # 打开交互页选择国家、类型和节点。
```

`select` 不会刷新订阅。它从本地已加载的节点清单中选择；节点选项可按交互页面提示输入国家代码、类型代码或节点序号。只有一个节点的筛选项会直接选择。也可用下列形式：

```powershell
px select 5  # 切换到默认节点列表中的第 5 个节点。
px select "TW,3"  # 切换到台湾分组中的第 3 个节点。
px select "LOW,1"  # 切换到低倍率分组中的第 1 个节点。
px select auto  # 测速并切换到延迟最低的节点。
```

`select auto` 需要 Mihomo 正在运行，会测量节点延迟并选择测得延迟最低的节点。若核心尚未运行，普通节点选择会保存偏好，供下次启动使用。

## 查看状态与停止

```powershell
px status  # 查看核心、TUN、模式和当前节点状态。
px current  # 查看当前模式、节点延迟和订阅摘要。
px stop  # 停止 Mihomo 并检查网络恢复。
```

`status` 查看核心、TUN、模式和配置路径。`current` 查看当前模式、节点、延迟和订阅用量信息，并刷新当前订阅信息。`stop` 停止核心并检查网络路由恢复。

## 下一步

- [安装与卸载](guides/install.md)
- [订阅管理](guides/subscriptions.md)
- [节点选择](guides/nodes.md)
- [命令目录](commands.md)：命令按功能分节说明，并附常用示例。
- [故障排查](troubleshooting.md)

