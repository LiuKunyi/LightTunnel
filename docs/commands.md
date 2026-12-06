# 命令参考

所有命令都通过 `px` 执行，命令名不区分大小写。尚未安装 `px` 时，可在项目目录运行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\main.ps1 <命令>`。命令也接受前置斜杠，例如 `px /start`。

## 启动与运行状态

| 命令 | 用途 |
| --- | --- |
| `px` | 显示 LightTunnel 与 Mihomo 版本。 |
| `px ?` | 显示简明帮助。 |
| `px start [-noUpdate] [-noTest]` | 启动 Mihomo 和 TUN。默认更新当前订阅并执行启动维护；没有订阅时进入添加流程。启用 TUN 需要时会请求管理员权限。 |
| `px stop` | 停止核心并检查、清理残留网络路由。 |
| `px restart [-noUpdate] [-noTest]` | 停止后重新启动。 |
| `px status` | 查看核心、TUN、模式、当前节点和配置路径。 |
| `px recover` | Mihomo 异常退出、网络路由异常时检查并清理遗留路由。 |

```powershell
px start  # 启动 Mihomo 和 TUN。
px status  # 查看核心、TUN、模式和当前节点状态。
px restart -noUpdate  # 重启 Mihomo，并跳过订阅更新。
px stop  # 停止 Mihomo 并检查网络恢复。
```

## 节点与模式

| 命令 | 用途 |
| --- | --- |
| `px list [-noUpdate] [-noTest]` | 按订阅原始顺序列出节点。默认刷新当前订阅；核心运行时测延迟。 |
| `px list order` | 按订阅顺序列出节点，与默认 `px list` 相同。 |
| `px list country` | 按识别出的国家/地区分组，并显示代码。 |
| `px list type` | 按倍率分组：`HIG` 高倍率、`NOL` 正常倍率（含未识别倍率）、`LOW` 低倍率。 |
| `px list delay [-noUpdate]` | 必须测速，按延迟升序排列；延迟相同时保持订阅顺序，不支持 `-noTest`。 |
| `px select` | 打开交互页选择国家/类型，再选择节点；服务器页输入 `0` 返回。按 `Ctrl+C` 取消。选择时不更新订阅。 |
| `px select <序号>` | 按默认节点列表序号切换。 |
| `px select <国家代码>,<序号>` | 按该国家分组中的序号切换，例如 `px select "TW,3"`。 |
| `px select <类型代码>,<序号>` | 按类型分组序号切换，例如 `px select "LOW,1"`。 |
| `px select auto` | 测试节点并选择延迟最低者；需要核心运行。 |
| `px current [-noUpdate] [-noTest]` | 显示当前模式、节点、延迟和订阅余量/期限摘要；默认刷新当前订阅。 |
| `px di` / `px ru` / `px go` | 切换直连、规则、全局代理模式；核心运行时立即生效，否则保存至下次启动。 |
| `px test [-noUpdate] [-noTest]` | 检查配置并测量当前节点入口和常见网站出口延迟；`-noTest` 仅保留配置检查。 |

```powershell
px list country  # 按国家和地区分组列出节点。
px select "TW,3"  # 切换到台湾分组中的第 3 个节点。
px list type  # 按高、正常、低倍率分组列出节点。
px select "LOW,1"  # 切换到低倍率分组中的第 1 个节点。
px current  # 查看当前模式、节点延迟和订阅摘要。
px ru  # 切换为规则分流模式。
px test  # 检查配置并测试节点入口和网站出口延迟。
```

## 订阅管理

| 命令 | 用途 |
| --- | --- |
| `px sub` | 查看订阅并交互切换；切换前刷新列表/目标订阅，失败时尝试使用可用的本地缓存。 |
| `px sub <序号>` | 按订阅列表序号切换。 |
| `px sub-add` | 交互添加远程订阅，先获取并验证后保存。 |
| `px sub-add <地址> <名称>` | 直接添加；名称必填，最多 22 个显示字符。 |
| `px import` | 交互导入本地 Mihomo/Clash YAML。 |
| `px import <文件路径> <名称>` | 导入本地文件并命名。 |
| `px sub-remove` | 交互选择订阅，确认后删除。 |
| `px sub-remove <序号>` | 确认后删除指定订阅。删除当前项时先尝试切换到列表中第一个剩余订阅；删除最后一项后会提示添加。 |
| `px edit sub` | 编辑订阅目录 JSON。 |
| `px edit sub <序号>` | 编辑对应订阅的原始配置；Base64 订阅会转换为可读 YAML 编辑并在保存时恢复格式。 |

订阅链接和节点配置可能含凭据，请勿提交到公开仓库或分享截图。远程订阅不能通过 `import` 代替添加；本地导入项不会执行远程更新。

```powershell
px sub-add  # 交互添加并验证远程订阅。
px sub-add "https://subscription.example/path" "示例机场"  # 添加指定订阅地址并设置名称。
px import "D:\Profiles\profile.yaml" "本地配置"  # 导入本地 YAML 文件并设置名称。
px sub  # 显示订阅列表并交互切换。
px sub-remove 2  # 确认后删除订阅列表中的第 2 项。
```

## 服务商信息

| 命令 | 用途 |
| --- | --- |
| `px spinfo [-noUpdate] [-noTest]` | 查看当前订阅的服务商、官网、流量、重置/到期时间和更新时间。 |
| `px spinfo-set auto` | 将当前订阅的官网、重置和到期信息恢复为自动识别。 |
| `px spinfo-set reset <日期>[,<周期天数>]` | 设置重置时间和周期；周期用于顺延重置日期，不能超过到期时间。 |
| `px spinfo-set reset auto` | 只恢复重置信息自动识别。 |
| `px spinfo-set exp <日期\|never\|auto>` | 设置到期时间、永不到期，或恢复自动识别。 |
| `px spinfo-set website <网址\|auto>` | 设置官网地址，或恢复自动识别。 |

日期可用 `YYYYMMDD`、`YYYYMMDDHH`、`YYYYMMDDHHmm` 或 `YYYYMMDDHHmmss`；省略的时间部分按 `0` 处理。重置周期以天为单位。

```powershell
px spinfo  # 查看当前订阅的用量、期限和官网信息。
px spinfo-set reset "20260909,30"  # 设置重置日期，并按 30 天周期顺延。
px spinfo-set exp 20261213  # 设置当前订阅的到期日期。
px spinfo-set exp never  # 将当前订阅设为永不到期。
px spinfo-set website "https://provider.example"  # 设置当前订阅的服务商官网。
```

## 更新与日志

| 命令 | 用途 |
| --- | --- |
| `px update` | 更新全部远程订阅，并检查规则资源、Mihomo Core、Microsoft Edit 和 LightTunnel 组件。 |
| `px update sub` | 打开订阅选择页；输入序号更新所选项，输入 `a` 更新全部。 |
| `px update sub <序号[,序号...]\|all>` | 更新一个、多个或全部远程订阅；本地导入项会跳过。 |
| `px update sources` | 检查 GeoIP/GeoSite 版本；有新版时自动下载并应用。 |
| `px update sources overwrite` | 无论版本是否变化，都下载并覆盖为最新版 GeoIP/GeoSite 资源。 |
| `px update mihomo` | 检查 Mihomo Core 版本；有新版时自动下载并应用。 |
| `px update mihomo overwrite` | 无论版本是否变化，都下载并覆盖为最新版 Mihomo Core。 |
| `px update lighttunnel` | 检查 LightTunnel 主程序和 Tab 补全；有新版时自动更新。 |
| `px update lighttunnel overwrite` | 无论版本是否变化，都执行最新版主程序和 Tab 补全的覆盖更新。 |
| `px logs [debug,info,warning,error]` | 打开日志页；省略等级显示所有可用等级。按 `Ctrl+S` 暂停，`Ctrl+Q` 恢复，`Ctrl+C` 返回。 |

```powershell
px update  # 更新全部远程订阅并检查程序和资源更新。
px update sub "1,3"  # 更新订阅列表中的第 1 和第 3 项。
px update sub all  # 更新全部远程订阅。
px update sources  # 检查版本，并在有新版时自动更新 GeoIP 和 GeoSite。
px update sources overwrite  # 即使已经是最新版，也重新下载并覆盖 GeoIP 和 GeoSite 资源。
px update mihomo  # 检查版本，并在有新版时自动更新 Mihomo Core。
px update mihomo overwrite  # 即使已经是最新版，也重新下载并覆盖 Mihomo Core。
px update lighttunnel  # 检查版本，并在有新版时自动更新主程序和 Tab 补全。
px update lighttunnel overwrite  # 即使已经是最新版，也重新执行主程序和 Tab 补全覆盖流程。
px logs warning,error  # 只显示 warning 和 error 等级日志。
```

## 配置与覆写

| 命令 | 用途 |
| --- | --- |
| `px edit config` | 编辑基础 Mihomo 配置 `config\config.yaml`。 |
| `px edit merge` | 编辑跨订阅使用的 Mihomo Merge 覆写 `config\merge.yaml`。 |
| `px edit script` | 编辑 PowerShell 覆写脚本 `config\override.ps1`。 |
| `px test -NoTest` | 修改配置后检查生成配置语法。 |

编辑器按项目内 `edit.exe`、系统 `edit.exe`、
otepad.exe` 的顺序查找。覆写错误或 YAML 格式错误可能导致配置无法启动；编辑后建议运行 `px test -NoTest`。

```powershell
px edit merge  # 编辑通用 Mihomo Merge 覆写文件。
px edit script  # 编辑 PowerShell 覆写脚本。
px edit config  # 编辑基础 Mihomo 配置文件。
px test -NoTest  # 检查生成后的 Mihomo 配置语法。
```

## 通用选项

`-noUpdate` 跳过命令中可选的更新流程；`-noTest` 跳过延迟测试和延迟输出。它们适用于支持这些步骤的命令，可同时使用。`list delay` 和 `select auto` 必须测速；`update` 及其子命令不接受这两个选项。

```powershell
px list -noUpdate -noTest  # 列出节点，不刷新订阅且不测速。
px current -noTest  # 查看当前状态，但跳过延迟测试。
px start -noUpdate  # 启动 Mihomo 和 TUN，但跳过订阅更新。
```
