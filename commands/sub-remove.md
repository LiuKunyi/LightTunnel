# `px sub-remove`

删除订阅。

## 语法

```powershell
px sub-remove
px sub-remove <序号>
```

## 说明

不带序号时交互选择订阅。指定序号时直接定位项目。两种方式都会在删除前要求确认。

删除当前订阅时，LightTunnel 会先尝试切换到列表中的第一个剩余订阅，再删除原订阅。删除最后一个订阅后会提示添加新订阅。该订阅关联的本地节点缓存和用量缓存会一并清理。

## 示例

```powershell
px sub-remove
px sub-remove 2
```

## 相关主题

- [`sub`](sub.md)
- [`sub-add`](sub-add.md)
