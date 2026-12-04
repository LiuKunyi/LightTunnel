# 安装与卸载

## 安装

在项目目录打开 Windows PowerShell 5.1，运行：

```powershell
.\Install.ps1
```

发行压缩包应包含 `Install.ps1` 和 `Sources.cab`。运行安装器并选择安装目录；它会从同目录 CAB 解压实际程序文件。也可以直接在完整项目目录运行 `Install.ps1`，从项目目录安装。安装完成后，向导会配置当前用户的 `px` PATH 和 Tab 补全，并登记到 Windows“已安装的应用”。

没有 CAB 时，只有在完整项目目录中运行才会从当前目录安装；仅有 `Install.ps1` 的发行包无法单独安装。

CAB 至少要包含 `main.ps1`、`Uninstall.ps1`、`config\config.yaml` 和 `config\countries.json`。将 `Install.ps1` 放在 CAB 旁边。安装器会在目标目录生成 `px.cmd`，并将其内置的 Tab 补全代码写入 PowerShell Profile。补全不需要额外文件。Mihomo、Edit 和 GeoIP/GeoSite 资源可按发行包大小与离线需求选择是否打包。

向导最后询问是否在 Windows 登录时自动启动 Mihomo TUN。选择启用时，Windows 会请求一次管理员授权并注册登录任务。手动运行 `px start` 时，TUN 仍可能触发 UAC。

安装完成后关闭并重新打开 PowerShell：

```powershell
px ?
px sub-add
px start
```

## 卸载

可从 Windows“已安装的应用”打开卸载程序，也可在安装目录运行：

```powershell
.\Uninstall.ps1
```

卸载向导先确认操作，再询问是否保留订阅、配置、缓存和日志。它会停止 Mihomo、删除本安装的登录启动任务和 `px` 配置，并移除应用列表登记。按向导完成 UAC 授权。

## 相关主题

- [安装向导](../commands.md)
- [快速入门](../getting-started.md)
- [复制到其他电脑](portable.md)
