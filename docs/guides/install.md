# 安装与卸载

## 安装

在项目目录打开 Windows PowerShell 5.1，运行：

```powershell
.\Install.ps1  # 启动安装向导并配置 LightTunnel。
```

发行压缩包应包含 `Install.ps1` 和 `Sources.cab`。首次运行安装器时确认安装目录，默认是 `%ProgramFiles%\LightTunnel`；它会从同目录 CAB 解压实际程序文件，并将 `Install.ps1` 一并复制到安装目录。向导会要求明确回答是否配置当前用户的 `px` PATH 和 Tab 补全，以及是否创建登录自启任务；空回车会要求重输，不会创建控制面板卸载登记。

首次安装缺少 CAB 时，安装器会在询问安装目录前报错退出。已安装目录中的 `Install.ps1` 可在没有 CAB 时重新运行，它会直接复用当前目录并重新配置本机设置。

CAB 至少要包含 `main.ps1`、`Uninstall.ps1`、`config\config.yaml` 和 `config\countries.json`。将 `Install.ps1` 放在 CAB 旁边。安装器会在目标目录生成 `px.cmd`，并将其内置的 Tab 补全代码写入 PowerShell Profile。补全不需要额外文件。Mihomo、Edit 和 GeoIP/GeoSite 资源可按发行包大小与离线需求选择是否打包。

向导最后询问是否在 Windows 登录时自动启动 Mihomo TUN。任务名为 `LightTunnel-TUN`，位于任务计划程序库根目录。权限不足时会请求一次 UAC；同一次安装流程会复用已提升权限，不会为登录任务再次请求。登录时运行的 PowerShell 和 Mihomo 命令均使用隐藏窗口。手动运行 `px start` 时，TUN 仍可能触发 UAC。

安装完成后关闭并重新打开 PowerShell：

```powershell
px ?  # 显示可用命令和参数说明。
px sub-add  # 交互添加并验证远程订阅。
px start  # 启动 Mihomo 和 TUN。
```

## 卸载

在安装目录运行卸载脚本：

```powershell
.\Uninstall.ps1  # 启动卸载向导。
```

卸载向导先确认操作，再询问是否保留订阅、配置、缓存和日志。它会停止 Mihomo、删除本安装的登录启动任务和 `px` 配置。按向导完成 UAC 授权。

## 相关主题

- [安装向导](../commands.md)
- [快速入门](../getting-started.md)
- [复制到其他电脑](portable.md)
