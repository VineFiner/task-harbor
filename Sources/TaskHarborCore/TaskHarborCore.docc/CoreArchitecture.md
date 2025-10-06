# Core Architecture

本节详细说明核心对象及其交互。

## YAMLConfigurationManager

- 解析：将 YAML 文本解码为 `WorkflowSpec`。
- 校验：基础解析失败直接返回错误；语义校验包括：
  - name 非空
  - jobs 至少一个
  - 每个 job 至少一个 step，且 step 需包含 `run` 或 `uses`
  - `needs` 所引用的 job 必须存在
  - 可选 `artifacts` 字段的每项必须提供非空 `path`

## BuildEngine

- 选择可执行批次：对仍待执行的 jobs，若 `needs` 为空或全部已完成，则进入同一批次执行。
- 同批并行：同批的多个 job 并发执行；批内任一失败，整批结束并短路后续批次。
- 步骤执行：顺序执行 `steps`：
  - `run`：合并环境变量，调用 ``SubprocessManager/executeShellStreaming(_:in:env:timeout:onStdout:onStderr:)``。
  - 输出：将 stdout/stderr 回调给 ``BuildEventReporter/stepOutput(jobKey:index:stdout:stderr:)``。
  - 退出码非 0 视为失败。
  - `uses`：尚未实现，直接失败并提示。
  - 步骤成功后，如存在 `artifacts`，上报 ``BuildEventReporter/stepArtifacts(jobKey:index:artifacts:)``。
- 事件上报：在 job/step 的开始与结束处调用 ``BuildEventReporter``；产物由 reporter 实现持久化。

## BuildQueue

- 状态：`queued/running/success/failed/cancelled`
- 能力：`enqueue`、`cancel`、`status(of:)`、`position(of:)`、`shutdown()`
- 并发：`maxConcurrentBuilds` 控制并发上限，内部以 `Task` 跟踪运行项并在完成后续触发。

## SubprocessManager

- 默认超时：可通过构造参数设置（由应用注入环境变量控制）。
- 执行模型：`/bin/bash -lc`，支持工作目录与环境透传（覆盖当前进程 env）。
- 超时控制：由上层传入 timeoutSeconds；实际超时处理可通过 Task 取消/信号终止策略。