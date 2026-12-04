# `px select`

切换当前 Mihomo 节点。

## 语法

```powershell
px select
px select <序号>
px select <国家代码>,<序号>
px select <类型代码>,<序号>
px select auto
```

## 说明

不带参数时打开交互选择页。页面先选国家/地区或倍率类别，再选节点；服务器页输入 `0` 返回上一步。按 `Ctrl+C` 取消。该命令使用已有节点清单，不更新订阅。

类型代码为 `HIG`、`NOL`、`LOW`。序号与相应 `list` 视图中的节点顺序对应。核心未运行时，普通选择会保存节点偏好供下次启动使用。

## 示例

```powershell
px select
px select 5
px select JP,2
px select LOW,1
px select auto
```

`auto` 需要核心运行并测量节点延迟，选择延迟最低的节点；它不接受 `-noTest`。

## 相关主题

- [`list`](list.md)
- [`list country`](list-country.md)
- [`list type`](list-type.md)
