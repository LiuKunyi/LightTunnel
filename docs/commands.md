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
px start
px status
px restart -noUpdate
px stop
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
| `px select <国家代码>,<序号>` | 按该国家分组中的序号切换，例如 `px select TW,3`。 |
| `px select <类型代码>,<序号>` | 按类型分组序号切换，例如 `px select LOW,1`。 |
| `px select auto` | 测试节点并选择延迟最低者；需要核心运行。 |
| `px current [-noUpdate] [-noTest]` | 显示当前模式、节点、延迟和订阅余量/期限摘要；默认刷新当前订阅。 |
| `px di` / `px ru` / `px go` | 切换直连、规则、全局代理模式；核心运行时立即生效，否则保存至下次启动。 |
| `px test [-noUpdate] [-noTest]` | 检查配置并测量当前节点入口和常见网站出口延迟；`-noTest` 仅保留配置检查。 |
| `px check` | 只检查生成后的 Mihomo 配置语法，不做网站测速。 |

```powershell
px list country
px select TW,3
px list type
px select LOW,1
px current
px ru
px test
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
px sub-add
px sub-add "https://subscription.example/path" "示例机场"
px import "D:\Profiles\profile.yaml" "本地配置"
px sub
px sub-remove 2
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
px spinfo
px spinfo-set reset 20260909,30
px spinfo-set exp 20261213
px spinfo-set exp never
px spinfo-set website "https://provider.example"
```

## 更新与日志

| 命令 | 用途 |
| --- | --- |
| `px update` | 更新全部远程订阅，并检查规则资源、Mihomo Core、Microsoft Edit 和 LightTunnel 组件。 |
| `px update sub` | 打开订阅选择页；输入序号更新所选项，输入 `a` 更新全部。 |
| `px update sub <序号[,序号...]\|all>` | 更新一个、多个或全部远程订阅；本地导入项会跳过。 |
| `px update sources` | 只检查 GeoIP/GeoSite 规则资源是否需要更新。 |
| `px update sources overwrite` | 强制下载并覆盖 GeoIP/GeoSite 规则资源。 |
| `px update mihomo` | 只检查 Mihomo Core 是否有新版本。 |
| `px update mihomo overwrite` | 强制下载并覆盖 Mihomo Core。 |
| `px update lighttunnel` | 只检查 LightTunnel 主程序和 Tab 补全是否有更新。 |
| `px update lighttunnel overwrite` | 强制覆盖更新 LightTunnel 主程序及可更新的 Tab 补全。 |
| `px logs [debug,info,warning,error]` | 打开日志页；省略等级显示所有可用等级。按 `Ctrl+S` 暂停，`Ctrl+Q` 恢复，`Ctrl+C` 返回。 |

`px update` 会执行实际更新。`px update sources`、`px update mihomo` 和 `px update lighttunnel` 只检查版本，不下载或覆盖文件；在对应命令后加 `overwrite` 才会强制下载并覆盖。`px update sub` 是实际更新订阅，不受这条规则影响。

```powershell
px update                         # 更新订阅，并检查、更新资源和程序组件
px update sub 1,3                 # 更新订阅列表中的第 1 和第 3 项
px update sub all                 # 更新所有远程订阅
px update sources                 # 只检查 GeoIP/GeoSite 规则资源是否需要更新
px update sources overwrite      # 强制下载并覆盖 GeoIP/GeoSite 规则资源
px update mihomo                  # 只检查 Mihomo Core 是否有新版本
px update mihomo overwrite       # 强制下载并覆盖 Mihomo Core
px update lighttunnel             # 只检查 LightTunnel 主程序和 Tab 补全
px update lighttunnel overwrite  # 强制覆盖 LightTunnel 主程序及可更新的补全
px logs warning,error            # 只显示 warning 和 error 级别的日志
```

## 配置与覆写

| 命令 | 用途 |
| --- | --- |
| `px edit config` | 编辑基础 Mihomo 配置 `config\config.yaml`。 |
| `px edit merge` | 编辑跨订阅使用的 Mihomo Merge 覆写 `config\merge.yaml`。 |
| `px edit script` | 编辑 PowerShell 覆写脚本 `config\override.ps1`。 |
| `px check` | 修改配置后检查生成配置语法。 |

编辑器按项目内 `edit.exe`、系统 `edit.exe`、`notepad.exe` 的顺序查找。覆写错误或 YAML 格式错误可能导致配置无法启动；编辑后建议运行 `px check`。

```powershell
px edit merge
px edit script
px edit config
px check
```

## 通用选项

`-noUpdate` 跳过命令中可选的更新流程；`-noTest` 跳过延迟测试和延迟输出。它们适用于支持这些步骤的命令，可同时使用。`list delay` 和 `select auto` 必须测速；`update` 及其子命令不接受这两个选项。

```powershell
px list -noUpdate -noTest
px current -noTest
px start -noUpdate
```
