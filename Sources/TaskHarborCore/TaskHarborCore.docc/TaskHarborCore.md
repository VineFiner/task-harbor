# ``TaskHarborCore``

TaskHarbor 的核心执行与编排引擎，负责：
- YAML 工作流解析与语义校验（含步骤 `artifacts`）
- 构建执行引擎（批次/并发/短路，产物上报）
- 构建任务队列（并发度限制/取消/状态）
- 子进程管理（超时/终止/输出采集）
- 内置模板注册表（如 `flutter-android`）

## 概览

`TaskHarborCore` 暴露的核心能力：
- ``YAMLConfigurationManager``：解析 `WorkflowSpec`，并进行语义校验（name/jobs/needs/steps/run/uses/artifacts）。
- ``BuildEngine``：按 `needs` 进行拓扑分批执行，同批并行；逐步串行执行 `run`，通过 ``SubprocessManager`` 启动 shell，并在步骤成功时上报产物。
- ``BuildQueue``：`actor` 实现的有界并发队列，支持入队、取消、查询状态/位置，优雅停止。
- ``SubprocessManager``：封装 `/bin/bash -lc`，支持超时、采集 stdout/stderr/exitCode。
- ``TemplatesRegistry``：内置模板工厂（例如 ``TemplatesRegistry/TemplateKey-swift.enum/flutterAndroid``）。

文档索引：
- <doc:CoreArchitecture>
- <doc:EngineTutorial>

## 关联模块

- 应用服务在 ``TaskHarbor`` 目标内通过 App.storage 注入：
  - `app.yamlValidator` 使用 ``YAMLConfigurationManager``
  - `app.subprocessManager` 使用 ``SubprocessManager``
  - `app.buildEngine` 使用 ``BuildEngine``
  - `app.buildQueue` 使用 ``BuildQueue``

## 线程安全与并发

- ``BuildQueue`` 与 ``SubprocessManager`` 为 `actor`，避免数据竞争。
- ``BuildEngine`` 为 `Sendable`，在并发批次中安全使用。
- 事件上报协议 ``BuildEventReporter`` 需是 `Sendable`，实现者自行保证内部一致性。

## 失败与重试

当前策略：
- 任一批次中存在失败即短路整个工作流。
- `uses` 暂未实现，遇到 `uses` 会返回失败并记录错误。
- 产物上报通过 ``BuildEventReporter/stepArtifacts(jobKey:index:artifacts:)`` 回调实现，落库逻辑由上层应用（如 `BuildDBReporter`）承担。

可扩展建议：
- 按 step/job 维度的重试策略与退避。
- `uses` 插件机制，内置通用动作库与环境预设。