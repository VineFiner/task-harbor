# TaskHarbor: 基于 Swift Vapor 的 CI/CD 任务管理系统设计文档

作者: 团队  
更新时间: 2025-10-07

## 1. 概述

TaskHarbor 是一个基于 Swift Vapor 开发的轻量 CI/CD 任务编排与执行平台，面向多种构建任务类型：
- Flutter Android 打包（apk/aab）
- iOS 应用构建（xcodebuild/fastlane）
- 通用代码构建（编译、测试、打包、发布）
- 可扩展的自定义步骤

核心特性：
- 使用 swift-subprocess 执行 Shell 步骤（隔离、超时、输出捕获）
- 使用 Yams 解析 YAML 工作流配置（与 GitHub Actions 风格兼容）
- 支持 webhook 触发（如 GitHub/GitLab/自定义）
- 可观测性与审计（日志、状态、产物、指标）
- 可配置的执行队列与并发策略（串/并行、矩阵）
- 权限与安全（最小权限、敏感变量、凭证管理）

非目标：
- 不替代完整的 GitHub Actions 或 Jenkins，仅作为内网可控/可嵌入的 CI/CD 编排器。
- 不提供分布式多 agent 节点（第一阶段），后续 Roadmap 计划扩展。


---

## 2. 架构设计

### 2.1 总体架构

运行模式：
- 单体应用（Single Process App）：所有组件运行于同一进程与主机内，便于部署与维护，默认使用 SQLite 存储。
- 预留扩展接口：调度器、执行器、日志与产物服务均以协议抽象，未来可外接 Agent/Worker。

- Web/API 层（Vapor）
  - RESTful API：任务创建、状态查询、日志获取、产物下载
  - Webhook 入口：接入 GitHub/GitLab 等事件，触发 Pipeline
  - 鉴权中间件：Token/API Key、HMAC 校验（X-Hub-Signature-256）

- 核心服务层（TaskHarborCore）
  - Pipeline 解析：Yams 解析器，将 YAML 映射为内部 DSL
  - 调度器/执行器：将 Job/Step 放入执行队列，管理并发与依赖
  - 子进程执行：swift-subprocess 运行 Shell/工具链，收集日志与退出码
  - 日志与产物：流式日志存储、产物归档与签名
  - 变量与机密：注入环境变量、加密存储机密

- 数据访问层（Models/Services/Migrations）
  - SQLite 为默认（单体部署）；生产可切换 PostgreSQL（通过 DB_URL 配置）
  - 数据模型：Pipeline、Run、Job、Step、Artifact、Secret、WebhookSubscription

- 前端视图（后期）
  - 简单的任务控制台与日志浏览（现阶段以 API + 文档为主）

### 2.2 模块划分

- Sources/TaskHarbor（Vapor App）
  - Controllers：API、Webhook、Artifacts、Health
  - Middleware：Auth、RequestID、RateLimit
  - Services：Schedulers、Runners、Loggers
  - Models/DTOs：数据库模型与传输对象
  - Migrations：数据库迁移

- Sources/TaskHarborCore（核心）
  - DTOs：PipelineSpec、JobSpec、StepSpec、MatrixSpec 等
  - Models：内部领域模型
  - Services：PipelineParser（Yams）、Executor（swift-subprocess）、ArtifactService、SecretService
  - Workflows：内置 Job 模板（Flutter、iOS、Generic）

### 2.3 运行模式与扩展接口（单体为主，预留 Agent）

- 抽象协议：
  - RunnerProtocol：提交/取消/查询 Job 与 Step 状态
  - LogSinkProtocol：追加/查询日志，支持流式推送
  - ArtifactStorageProtocol：保存/读取/签名 URL
  - SecretProviderProtocol：读取/注入敏感变量
- 可替换实现：
  - 本地实现（默认）：单机执行 + 本地/对象存储
  - 远程实现（预留）：gRPC/HTTP 与外部 Agent 通信（不在 v0.x 范围内）
- 队列与并发：
  - 单进程内置队列，GLOBAL_CONCURRENCY 控制并发
  - concurrencyGroup 互斥，machineType 隔离（linux/macos）

---

## 3. 数据模型

推荐使用 PostgreSQL。字段简述如下（省略通用字段 id/createdAt/updatedAt 等）：

- pipelines
  - name（唯一）
  - repoURL
  - defaultBranch
  - yamlPath（默认 .taskharbor.yml）
  - isActive

- pipeline_runs
  - pipelineId
  - triggerType（manual/webhook/schedule/api）
  - triggerRef（branch/tag/commit）
  - status（queued/running/succeeded/failed/cancelled）
  - startedAt/finishedAt
  - actor（触发人/来源）

- jobs
  - runId
  - name
  - status
  - machineType（macos/linux/android）
  - concurrencyGroup（并发组）
  - needs（依赖 job 列表，JSON）
  - matrix（JSON，用于矩阵展开）
  - env（JSON）

- steps
  - jobId
  - name
  - shell（bash/zsh/sh）
  - run（命令）
  - timeoutSeconds
  - continueOnError
  - env（JSON）

- artifacts
  - runId/jobId/stepId
  - name
  - path
  - size
  - checksum
  - contentType
  - storageURL（对象存储/本地路径）

- webhook_subscriptions
  - name
  - secret
  - provider（github/gitlab/custom）
  - events（push/pr/tag 等）
  - pipelineId

- secrets
  - name（唯一）
  - scope（global/pipeline/job）
  - valueEncrypted
  - acl（角色/主体控制）

---

## 4. YAML 工作流规范（兼容 GitHub Actions 风格）

文件默认路径：.taskharbor.yml（可配置）

示例一：Flutter Android 打包
```yaml
name: flutter-android-build

on:
  push:
    branches: [ "main" ]

env:
  ANDROID_HOME: /opt/android/sdk

jobs:
  build-android:
    runs-on: linux
    timeout-minutes: 30
    steps:
      - name: Checkout
        run: git clone ${{ inputs.repo_url }} repo && cd repo && git checkout ${{ inputs.ref }}

      - name: Setup Flutter
        run: |
          curl -s https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.22.2-stable.tar.xz -o flutter.tar.xz
          tar xf flutter.tar.xz
          export PATH="$PWD/flutter/bin:$PATH"
          flutter --version

      - name: Flutter pub get
        run: |
          export PATH="$PWD/flutter/bin:$PATH"
          cd repo
          flutter pub get

      - name: Build AAB
        env:
          KEYSTORE_PASSWORD: ${{ secrets.KEYSTORE_PASSWORD }}
        run: |
          export PATH="$PWD/flutter/bin:$PATH"
          cd repo
          flutter build appbundle --release
        artifacts:
          - path: repo/build/app/outputs/bundle/release/app-release.aab
            name: app-release.aab
```

示例二：iOS 构建（需 macOS runner）
```yaml
name: ios-build

on:
  workflow_dispatch: {}

jobs:
  build-ios:
    runs-on: macos
    steps:
      - name: Checkout
        run: git clone ${{ inputs.repo_url }} repo && cd repo && git checkout ${{ inputs.ref }}

      - name: Xcode build
        env:
          MATCH_PASSWORD: ${{ secrets.MATCH_PASSWORD }}
        run: |
          cd repo
          xcodebuild -scheme App -configuration Release -sdk iphoneos -derivedDataPath build
        artifacts:
          - path: repo/build/Build/Products/Release-iphoneos/App.app
            name: App.app
```

示例三：通用构建（矩阵）
```yaml
name: generic-matrix

on:
  push: { branches: ["main"] }

jobs:
  test:
    runs-on: linux
    strategy:
      matrix:
        swift: ["5.9", "6.0"]
    steps:
      - name: Setup Swift
        run: echo "Use swift \${{ matrix.swift }}"
      - name: Build
        run: swift build -v
      - name: Test
        run: swift test -v
```

语义说明：
- on：触发条件（push、pull_request、tag、workflow_dispatch、自定义）
- jobs：多个作业，可并行；通过 needs 建立依赖
- steps：顺序执行；可指定 env、timeout、continue-on-error、artifacts
- strategy.matrix：矩阵展开生成多个 job 实例
- secrets：通过 ${{ secrets.NAME }} 注入
- inputs：webhook 或 API 调用时传入 ${{ inputs.xxx }}

---

## 5. 触发与集成

### 5.1 Webhook 触发

- 路由：POST /webhooks/:subscriptionId
- 签名：X-Hub-Signature-256（HMAC-SHA256），payload 使用原始 body
- Provider 解析：
  - GitHub push/pull_request/release
  - GitLab push/merge_request
  - 自定义事件（需提供 branch/tag/ref）

- 映射：
  - 根据 subscription.pipelineId 定位 Pipeline
  - 解析 repoURL/ref（branch/tag/sha）
  - 加载 YAML，生成 PipelineRun，入队执行

示例请求头：
- X-GitHub-Event: push
- X-Hub-Signature-256: sha256=...

### 5.2 GitHub Actions 风格

- 兼容 jobs/steps/env/secrets/matrix
- 不实现完整 actions 复用（uses），通过内置模板或自定义 steps 替代
- 后续可支持 actions/uses 的子集映射

---

## 6. 执行引擎

### 6.1 子进程执行（swift-subprocess）

目标：
- 捕获 stdout/stderr（流式/分块）
- 退出码控制、超时中断、信号转发
- 环境变量注入、工作目录切换
- 资源限制（CPU/内存，后续扩展）

示例（简化 Swift 代码片段）：
```swift
import TaskHarborCore
import Subprocess // swift-subprocess
import Foundation

struct ShellExecutor {
    func run(command: String, env: [String: String], cwd: URL?, timeout: TimeInterval?) async throws -> ExecResult {
        var proc = Subprocess(command: ["/bin/bash", "-lc", command])
        proc.currentDirectoryURL = cwd
        proc.environment = ProcessInfo.processInfo.environment.merging(env) { _, new in new }

        let outputStream = AsyncStream<String> { continuation in
            proc.stdoutHandler = { data in
                if let s = String(data: data, encoding: .utf8) {
                    continuation.yield(s)
                }
            }
            proc.stderrHandler = { data in
                if let s = String(data: data, encoding: .utf8) {
                    continuation.yield(s)
                }
            }
            proc.terminationHandler = { _ in continuation.finish() }
        }

        let start = Date()
        try proc.spawn()

        // 可并发消费日志并写入存储
        for await line in outputStream {
            // append to step log sink
            await LogService.shared.append(line)
        }

        if let t = timeout {
            let deadline = start.addingTimeInterval(t)
            while Date() < deadline && proc.isRunning {
                try await Task.sleep(nanoseconds: 200_000_000)
            }
            if proc.isRunning {
                proc.terminate() // 或 send SIGKILL
                throw ExecutionError.timeout
            }
        }

        let status = proc.exitStatus()
        return ExecResult(code: status, duration: Date().timeIntervalSince(start))
    }
}
```

注意：
- 使用 /bin/bash -lc 以支持多行与管道
- 对输出进行大小限制与脱敏（避免泄露 secrets）
- 统一日志格式，按 step-id 归档

### 6.2 Yaml 解析（Yams）

```swift
import Yams

struct PipelineSpec: Decodable { /* name, on, jobs... */ }

final class PipelineParser {
    func parse(from yaml: String) throws -> PipelineSpec {
        let decoder = YAMLDecoder()
        return try decoder.decode(PipelineSpec.self, from: yaml)
    }
}
```

- Decodable 模型应覆盖 jobs/steps/strategy/env/secrets 等字段
- 对未知字段容错，保留原始节点以便未来扩展
- 验证规则：必须存在至少一个 job；step.run 非空；timeout 合理范围

### 6.3 调度与并发

- 队列：
  - runQueue：PipelineRun 级
  - jobQueue：Job 级（受 needs 与并发组控制）
- 并发策略：
  - 全局并发上限（配置）
  - machineType 隔离（linux/macos）
  - concurrencyGroup 保证互斥
- 矩阵展开：对 matrix 进行笛卡尔展开生成多个 job 实例

---

## 7. API 设计（Vapor）

基础 URL 前缀：/api/v1

- POST /pipelines
  - body: { name, repoURL, defaultBranch, yamlPath }
  - resp: Pipeline

- GET /pipelines/:id
- PATCH /pipelines/:id
- POST /pipelines/:id/runs
  - body: { ref, inputs?, secretsOverride? }
  - resp: PipelineRun

- GET /runs/:id
- POST /runs/:id/cancel
- GET /runs/:id/logs?job=...&step=...
  - 流式日志（SSE 或 chunked）
- GET /artifacts/:id/download
- POST /webhooks/:subscriptionId
- POST /secrets
- GET /health

示例 Vapor 控制器片段：
```swift
import Vapor
import TaskHarborCore

struct RunsController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let runs = routes.grouped("api", "v1", "runs")
        runs.get(":id", use: getRun)
        runs.post(":id", "cancel", use: cancel)
    }

    func getRun(_ req: Request) async throws -> PipelineRunDTO {
        let id = try req.parameters.require("id", as: UUID.self)
        return try await RunService.shared.fetchDTO(id: id)
    }

    func cancel(_ req: Request) async throws -> HTTPStatus {
        let id = try req.parameters.require("id", as: UUID.self)
        try await RunService.shared.cancel(runId: id)
        return .ok
    }
}
```

---

## 8. 安全与合规

- 鉴权：
  - API Key/Bearer Token（来源：secrets/ACL）
  - Webhook HMAC 校验（拒绝无签名请求）
- 机密：
  - secrets 加密存储（AES-GCM），运行时解密注入 env
  - 日志脱敏：匹配并替换机密值为 "***"
- 隔离：
  - 子进程使用受限 PATH、默认禁网（可选）与限权用户
  - 工作目录沙箱，构建完成清理
- 资源：
  - 每 step 超时、日志上限、产物大小限制
- 审计：
  - 记录触发来源、变更、下载行为

---

## 9. 内置工作流模板

- Flutter Android:
  - 预置步骤：Android SDK/Flutter 安装、缓存目录、keystore 注入
- iOS:
  - 预置步骤：Xcode 选择、证书与描述文件管理（可与 fastlane match 对接）
- Generic:
  - 标准编译/测试/打包流程、矩阵参数支持

模板以 Swift 形式提供生成器，亦可作为 YAML 片段引用。

---

## 10. 产物管理

- 存储：
  - 本地磁盘（开发）
  - 对象存储（S3/MinIO，生产推荐）
- 元数据：
  - name、checksum、contentType、size、关联 run/job/step
- 下载：
  - 带权限校验与一次性签名 URL（短期）

---

## 11. 监控与日志

- 日志：
  - 实时推送（SSE）
  - 分片存储（按 run/job/step）
  - 搜索索引（后续可接入 ELK/OpenSearch）
- 指标：
  - 执行时长、成功率、等待时间
  - 失败分布（按步骤与命令）
- 告警：
  - Webhook/Slack/邮件（失败/超时/重试）

---

## 12. 部署与运行

- 运行模式：单体应用（单进程队列执行，默认 SQLite）
- 运行环境：
  - Linux（通用/Flutter Android）
  - macOS（iOS 构建）
- 配置：
  - 环境变量：DB_URL、ARTIFACT_STORAGE、GLOBAL_CONCURRENCY、LOG_LEVEL
  - TLS 与反向代理（Nginx/Caddy）
- 迁移：
  - vapor run migrate
- 启动：
  - vapor run serve 或可执行产物

---

## 13. 开发与测试

- 单元测试：
  - YAML 解析用例（有效/无效/边界）
  - 子进程执行模拟（成功/失败/超时）
- 集成测试：
  - 端到端：创建 Pipeline -> 触发 Run -> 拉取日志 -> 下载产物
  - Webhook：签名校验与事件映射
- 本地调试：
  - 使用 SQLite 内存库
  - 使用临时目录作为工作空间/产物目录

---

## 14. 路线图（Roadmap）

- v0.1
  - 核心执行引擎、YAML 解析、Webhook 触发、日志/产物基础
- v0.2
  - 并发组、矩阵、SSE 日志、Artifact S3
- v0.3
  - 权限模型、UI 初版、缓存（依赖缓存）
- v0.4
  - 多 agent 节点、队列优先级、动态伸缩
- v1.0
  - 企业级安全与审计、策略引擎、插件生态

---

## 15. 关键代码骨架（建议）

目录已存在的基础上，建议新增/完善如下类型：

- TaskHarborCore/DTOs/PipelineSpec.swift
- TaskHarborCore/Services/PipelineParser.swift
- TaskHarborCore/Services/Executor.swift
- TaskHarbor/Controllers/WebhookController.swift
- TaskHarbor/Controllers/RunsController.swift
- TaskHarbor/Services/RunService.swift
- TaskHarbor/Services/SecretService.swift
- TaskHarbor/Middleware/AuthMiddleware.swift

示例：Webhook Controller 骨架
```swift
import Vapor
import TaskHarborCore

struct WebhookController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        routes.post("webhooks", ":subscriptionId", use: handle)
    }

    func handle(_ req: Request) async throws -> HTTPStatus {
        let id = try req.parameters.require("subscriptionId", as: UUID.self)
        let raw = req.body.data ?? .init()
        try await WebhookService.shared.verifyAndDispatch(subscriptionId: id, headers: req.headers, body: raw)
        return .accepted
    }
}
```

---

## 16. 配置示例

环境变量：
- DB_URL=sqlite:///var/taskharbor/taskharbor.db  # 默认单体模式使用 SQLite（文件路径可自定义）
- # 如需 PostgreSQL：DB_URL=postgres://user:pass@host:5432/taskharbor
- ARTIFACT_STORAGE=file:///var/taskharbor/artifacts
- GLOBAL_CONCURRENCY=4
- LOG_LEVEL=info
- WEBHOOK_HMAC_REQUIRED=true

---

## 17. 风险与权衡

- iOS 构建依赖 macOS Runner（硬件成本与调度弹性）
- 与 GitHub Actions 的差异（不完全兼容 actions/uses）
- 安全边界与多租户隔离的复杂度（后续考虑容器化/沙箱）
- 大型仓库 checkout 性能（建议浅克隆与缓存）

---

## 18. 结语

TaskHarbor 致力于提供可控、可扩展、易集成的 Swift 原生 CI/CD 能力。通过 swift-subprocess + Yams + Vapor 的组合，实现对多种构建类型的统一编排与执行，并保留与主流 YAML 工作流的心智模型一致性。