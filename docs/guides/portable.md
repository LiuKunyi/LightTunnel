# 在其他电脑使用

LightTunnel 的主程序从自身目录读取 Mihomo、配置、规则资源和运行数据。将整个安装目录复制到另一台电脑后，可直接从该目录运行：

```powershell
.\main.ps1 status
.\main.ps1 start
```

在新电脑运行 `Install.ps1` 并选择该目录，可配置本机的 `px` 命令、PowerShell Tab 补全、登录启动任务和“已安装的应用”登记。上述设置属于 Windows 本机，复制文件夹不会一并迁移。

订阅链接和节点文件可能包含凭据。复制或备份时应保护 `config\subscriptions.json`、本地节点文件和订阅缓存；不要把它们提交到公开仓库。

## 相关主题

- [安装与卸载](install.md)
- [订阅管理](subscriptions.md)
