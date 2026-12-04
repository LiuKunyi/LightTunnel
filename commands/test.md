# `px test`

校验配置并测试节点和网站连通性。

## 语法

```powershell
px test [-noUpdate] [-noTest]
```

## 输出

先检查 Mihomo 配置，再测量当前节点入口延迟和常见网站出口延迟。网站旁会显示按当前规则命中的代理方式。`-noUpdate` 跳过订阅刷新；`-noTest` 跳过延迟测量，只保留配置检查。

## 示例

```powershell
px test
px test -noUpdate
px test -noTest
```

## 相关主题

- [`check`](check.md)
- [`current`](current.md)
- [`logs`](logs.md)
