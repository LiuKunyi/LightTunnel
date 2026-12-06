# 故障排查

按下列步骤收集状态并定位常见问题。诊断输出或截图公开分享前，请先删除订阅地址、令牌、密码和节点凭据。

## 启动失败或没有可用节点

1. 执行 `px status` 确认 Mihomo 核心是否运行、API 是否响应以及当前配置路径。
2. 执行 `px list` 检查活动订阅的本地节点是否已加载。`select` 不会刷新订阅。
3. 执行 `px update sub` 更新订阅；必要时用 `px sub` 检查活动订阅是否正确。
4. 执行 `px test -NoTest` 检查生成后的 Mihomo 配置语法。
5. 若配置检查失败，查看 `logs\config-check.err.log`；启动或运行错误可查看 `logs\mihomo.err.log` 和 `logs\mihomo-manager.err.log`。

首次使用时确认添加的是 Mihomo/Clash YAML 或可识别的订阅链接。纯节点分享链接文件应通过支持的导入格式处理；内容必须能解析出节点。

## TUN 启动后网络异常

1. 先执行 `px stop` 正常停止 Mihomo。
2. 再执行 `px recover` 清理遗留 Mihomo 默认路由并刷新 DNS 缓存。
3. 执行 `px status` 确认 Mihomo 已停止，再检查 Windows 网络。
4. 网络恢复后再尝试 `px start`。若问题重复，保留 `logs` 中的错误日志供排查。

`路由清理已完成。` 表示清理步骤执行完毕，不代表工具已经访问外网验证连通性。

## 订阅更新失败

- 确认当前选择的订阅地址仍有效，并且服务商允许当前网络请求。
- 运行 `px update sub 1` 重试单个订阅，或运行 `px update sub` 选择要更新的订阅。
- 如果订阅已有可用缓存，`list` 可能继续显示缓存节点；缓存无法替代成功更新，也不会自动修复失效的订阅地址。
- 不要把完整订阅地址贴进公开问题。分享日志前先检查是否包含地址或鉴权信息。

## 节点切换失败

- 先运行 `px list` 确认节点已经从当前订阅加载。
- `px select` 不刷新订阅；如果节点列表过期，先执行 `px update sub` 或 `px list`。
- `px select auto` 需要核心运行且至少一个节点测出有效延迟；否则使用交互菜单或序号选择。
- 若核心未运行，选择结果会保存为下次启动的偏好；运行 `px start` 后检查 `px current`。

## 查看日志

```powershell
px logs  # 打开日志页并显示所有可用等级。
px logs warning,error  # 只显示 warning 和 error 等级日志。
```

日志页面支持方向键、PageUp/PageDown、Home/End 滚动；按 `Ctrl+S` 暂停输出，按 `Ctrl+Q` 恢复，按 `Ctrl+C` 返回命令行。

## 管理员权限与登录自启

启动 TUN、停止/恢复某些网络路由或设置登录自启时，Windows 可能显示 UAC。按当前 Windows 用户确认授权。PATH 和 Tab 补全设置仅影响当前用户，不需要管理员权限。

如果 `px` 命令或 Tab 补全不可用，重新打开 PowerShell；确认安装时已完成 PATH/Tab 补全配置，并确认安装目录仍在原位置。移动文件夹后重新运行 `Install.ps1`，按向导为当前电脑重新配置。

## 公开仓库前检查

`config\subscriptions.json`、`config\nodes.yaml`、`runtime\` 和 `logs\` 可能包含私有订阅信息或运行数据。`.gitignore` 已排除主要本地数据；发布前仍应检查暂存文件和提交内容，避免上传订阅 URL、密码、UUID、令牌或完整节点配置。

