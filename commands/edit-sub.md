# `px edit sub`

编辑订阅目录或订阅原始节点文件。

## 语法

```powershell
px edit sub
px edit sub <序号>
```

## 说明

不带序号时打开 `config\subscriptions.json`。指定序号时编辑该订阅的原始文件。Base64 节点文件会在编辑时解码成可读文本，保存时恢复原编码。

## 示例

```powershell
px edit sub
px edit sub 1
```

修改文件前确认序号和文件内容。无效 YAML 可能导致订阅节点不能加载。

## 相关主题

- [`sub-add`](sub-add.md)
- [`import`](import.md)
- [订阅管理指南](../guides/subscriptions.md)
