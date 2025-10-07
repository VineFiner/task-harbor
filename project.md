# TaskHarbor: 基于 Swift Vapor 的 CI/CD 任务管理系统设计文档

[说明]
本项目旨在提供一个基于 Swift Vapor 的 CI/CD 任务管理与执行平台，支持多种构建任务类型（Flutter Android、iOS、通用构建等），
采用 GitHub Actions 风格的 YAML 配置，支持 Webhook 触发，并通过 swift-subprocess 执行 shell 流程。
默认单体架构与 SQLite 存储，保留扩展点以便后续演进。

## 1. 架构概览
- Web 层：Vapor + 路由 + 控制器（API、Webhook、模板、日志流）
- 配置层：Yams 解析工作流 YAML（GitHub Actions 风格）
- 引擎层：swift-subprocess 执行步骤、收集日志、上报事件、产物归档
- 存储层：SQLite（Fluent ORM），本地文件系统存储工作区与构建产物
- 触发层：Webhook（GitHub/GitLab/Bitbucket 兼容），支持事件去重
- 可观测性：健康检查、简易 Metrics、SSE 日志流
- 生命周期服务：队列重建（可扩展）、后台清理任务

## 2. 关键依赖
- Vapor：Web 框架与生命周期
- Fluent + SQLite：ORM 与默认数据库
- Yams：YAML 解析
- swift-subprocess：子进程构建执行
- CryptoKit：Webhook 签名/哈希计算

## 3. 主要模块与职责
- Controllers
  - WorkflowController：工作流 CRUD/触发（预留）
  - BuildController：构建任务 API（预留）
  - WebhookController：处理 Webhook（事件去重并触发构建）
  - TemplateController：模板实例化、缺省回退
  - LogStreamController：SSE 实时日志
- Services
  - WorkspaceManager：工作区创建/清理、可写性探测
  - ArtifactGCService：产物清理与配额控制
  - WebhookEventService：Webhook 事件幂等去重
  - Redactor：日志脱敏
  - BuildMetrics：指标计数与耗时统计
  - FileSystemHealthService：磁盘健康/可用空间
- Models
  - WebhookEvent：记录 provider + eventId + payload 哈希，实现幂等
- Lifecycle
  - BackgroundMaintenance：每小时清理产物与工作区
  - QueueRebuilder：启动时队列自愈（当前降级为 no-op，占位扩展）

## 4. 工作流与 YAML
- GitHub Actions 风格：支持 jobs、steps、env、runs、artifacts 等
- 模板系统：内置 flutter-android 模板，自动生成 YAML；在缺省 YAML 时启用模板回退
- 示例（简化）：
```yaml
name: flutter-android
on: [push]
jobs:
  build:
    runs-on: linux
    steps:
      - name: Flutter pub get
        run: flutter pub get
      - name: Build AAB
        run: flutter build appbundle --release
        artifacts:
          - path: build/app/outputs/bundle/release/app-release.aab
            name: app-release.aab
            contentType: application/octet-stream
```

## 5. 执行与产物
- 执行：swift-subprocess 串联步骤，捕获 stdout/stderr，落盘与广播
- 产物：按构建 ID 存储到 data/artifacts/{buildId}/，并写入数据库（如配置）
- 工作区：data/workspaces/{buildId}/，构建完成按策略清理

## 6. Webhook 与安全
- Webhook 事件去重：provider + eventId + payload 哈希，如重复则 202 Accepted
- 签名校验（预留）：支持 GitHub/GitLab/Bitbucket 的 HMAC 校验
- 日志脱敏：环境变量关键字 + 常见密钥正则替换为 ***

## 7. 可观测性与健康检查
- /health/live：进程存活探针
- /health/ready：数据库可达（用 WebhookEvent 查询）、工作区可写、磁盘可用率阈值校验
- /metrics：简易指标输出（Prometheus 文本格式）

## 8. 配置与部署
- configure.swift：仅做项目级注册/挂载（迁移、服务、生命周期、路由）
- 环境变量：
  - DISK_READY_THRESHOLD_PERCENT（默认 10）
  - ARTIFACT_RETENTION_DAYS（默认 7）
  - WORKSPACE_RETENTION_DAYS（默认 14）
  - STORAGE_QUOTA_GB（默认 50）
- 默认 SQLite，后续可扩展 Postgres/MySQL
- 默认本地文件系统存储，后续可扩展对象存储

## 9. 验收标准与阶段性取舍
- 当前验收聚焦：Linux 环境下构建 Flutter 安卓应用
  - 不使用强制超时杀进程（等待 swift-subprocess 后续完善）
  - 不接入 S3，全部本地存储与回收
  - 队列重建暂为 no-op（保留接口，避免编译风险）
- 仍保留扩展性：iOS/通用构建、分布式执行、持久化队列、远程缓存/镜像仓库等

## 10. 快速开始
- 构建
  - swift build
- 运行（示例）
  - swift run Run
- 模板物化
  - POST /api/v1/templates/flutter-android/materialize
    - body: { "repository": "org/repo", "name": "main", "options": { ... } }
- Webhook
  - 配置 GitHub/GitLab Webhook 指向 /api/v1/webhooks/{provider}
  - 重复事件将被自动忽略（返回 202）

## 11. 最佳实践清单（摘要）
- 工作区隔离：每个构建独立目录，完成后按策略清理
- 幂等性：Webhook 事件去重，避免重复触发
- 产物治理：保留期 + 配额控制，避免磁盘爆满
- 日志安全：统一脱敏策略，防止敏感信息泄漏
- 健康探针：DB 可达、工作区可写、磁盘阈值
- 并发安全：Sendable 策略与 Task 使用规范
- 配置边界：configure.swift 仅做“注册/挂载”，业务逻辑在服务内

---

# 附录B：下一步演进建议

- 队列持久化：引入队列表（status、priority、attempts），重启恢复与限流
- 执行隔离：引入容器/sandbox，与 runner 抽象，支持 Linux/Android/iOS 多平台
- 凭据与密钥：集中管理（Vault/KMS），按构建注入短期凭据
- 缓存：Flutter/Gradle/Pub 缓存复用策略，减少冷启动时间
- 观测性：结构化日志、分布式追踪、完善指标（队列长度、失败率、P50/P95）
- 安全：Webhook HMAC 校验默认开启，API Token/ACL 强化
