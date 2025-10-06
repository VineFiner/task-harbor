@Tutorials(name: "执行引擎上手指南")

## 简介

本教程将演示如何使用 ``BuildEngine`` 与 ``SubprocessManager`` 执行一个最小工作流，并对执行事件进行上报。

### 先决条件
- 已创建 `Application` 并注入 `SubprocessManager` 与 `BuildEngine`
- 可选：实现一个简易的 ``BuildEventReporter`` 将事件打印到日志

## 创建工作流

```swift
let yaml = """
name: demo
jobs:
  build:
    steps:
      - name: echo
        run: echo "Hello, TaskHarbor!"
"""
let validator = YAMLConfigurationManager()
let spec = try validator.parse(yaml)
```

## 执行工作流

```swift
let reporter = ConsoleReporter() // 自定义，实现 BuildEventReporter
let (ok, err) = await app.buildEngine.run(
  spec: spec,
  baseEnv: [:],
  workingDirectory: URL(fileURLWithPath: app.directory.workingDirectory),
  reporter: reporter
)
```

## 处理结果

- `ok == true` 表示所有批次/步骤成功。
- `err` 包含第一处失败的错误原因（如子进程非零退出码或 `uses` 未实现）。