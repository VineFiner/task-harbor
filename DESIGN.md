# TaskHarbor 后端设计说明（单体、单租户、SQLite）

本说明明确系统范围、非目标、架构与关键设计原则，以避免后续歧义。该应用为单体应用（Monolith），单租户（Single-tenant），数据存储使用 SQLite。

## 1. 范围与目标
- 应用形态：单体应用（单进程服务），无需拆分微服务或多组件。
- 租户模型：单租户。系统内不区分租户边界，也不提供租户隔离与配额。
- 数据存储：仅使用 SQLite（本地文件）。不要求 PostgreSQL/MySQL 等外部数据库。
- 核心能力：
  - 构建执行：队列、并发调度、步骤执行、日志流式输出、制品（Artifacts）管理。
  - 工作流：基于 YAML 的工作流配置，模板生成与上传/下载/删除。
  - 连接仓库：仓库配置、分支查询（可通过 Git Provider API 或 ls-remote 代理）。
  - Webhooks：GitHub/GitLab/Bitbucket 入站事件处理与事件查询。
  - 运行与部署：Docker 镜像构建、docker-compose 运行；也可直接 `swift run`。

## 2. 非目标（明确不做）
- 多租户与租户隔离：不实现租户粒度的权限、资源配额、账单或跨租户隔离。
- 分布式服务与外部 Runner：不规划多节点分布式与外部构建执行器；构建在本节点完成。
- 复杂鉴权体系：不引入 OIDC/JWT/RBAC 等复杂体系，默认使用 API Key（可选限流）。

## 3. 架构概览
- 分层：
  - Web 层：Vapor 路由与控制器（Builds、Workflows、Repos、Credentials、Webhooks、Templates），Leaf 视图（如有）。
  - 核心引擎：BuildQueue（Actor）、BuildEngine（并发批次调度）、YAMLConfigurationManager（解析/校验）、Workspace/Artifacts 管理。
  - 存储：Fluent + SQLite（迁移与基础索引），产物与工作区文件目录结构：
    - data/artifacts/{buildId}/...
    - data/workspaces/{buildId}/...
- 部署：Dockerfile 多阶段构建；docker-compose 提供 app/migrate/revert。

## 4. 数据与配置
- SQLite 文件位置：默认在应用工作目录下（如 `task-harbor/db.sqlite` 或配置中指定）。
- 工作流存储：文件系统路径 `data/workflows/{repository}/{name}.yaml`（已统一路径前缀）。
- 配置来源：环境变量与 `.env`；敏感信息不写入代码库。

## 5. 稳定性与治理能力（定义与落地）
稳定性与治理能力用于保证系统在长期运行中的可靠与可控。

- 稳定性（Reliability & Resilience）
  - 故障处理：构建步骤失败可标记与上报，日志保留便于诊断；队列支持取消/重启。
  - 并发与背压：BuildQueue 限制并发数，避免过载；必要时拒绝或排队请求。
  - 资源约束：磁盘健康检查与阈值（Health/Ready/Liveness），Artifacts 清理（保留期/容量）。
  - 幂等性：Webhook 事件存档与哈希检查，避免重复触发；构建触发尽量支持去重键。
  - 可观测性：结构化日志（建议）、Prometheus 指标（队列深度、成功率、时延分布）、健康探针。
- 治理能力（Governance）
  - 访问控制：API Key 校验与基础限流；无需多租户 RBAC，但需避免未授权访问。
  - 审计与可追溯：建议记录关键操作事件（上传/删除工作流、触发/取消构建、下载制品）。
  - 配置管理：Webhook 密钥、仓库凭证等通过 API 管理；严禁将密钥写入日志或持久明文（以最小暴露原则处理）。
  - 生命周期策略：Artifacts 回收策略、工作区清理定时任务；版本升级的迁移脚本与回滚机制（migrate/revert）。
  - 变更管理：重要配置变更需二次确认或审计记录；建议在 CI 中执行构建与基本测试。

注：在单体、单租户前提下，治理重点为“访问控制与审计”、“资源生命周期管理”、“配置变更审计”，不涉及跨租户与复杂权限模型。

## 6. 接口与约定（与前端对齐）
- 基础前缀：`/api/v1`
- 仓库 Repos：
  - GET `/api/v1/repos`
  - POST `/api/v1/repos`
  - PUT `/api/v1/repos/:id`
  - DELETE `/api/v1/repos/:id`
  - GET `/api/v1/repos/:id/branches`
- 凭证 Credentials：
  - GET `/api/v1/credentials`
  - POST `/api/v1/credentials`
  - GET `/api/v1/credentials/:id`
  - PUT `/api/v1/credentials/:id`
  - DELETE `/api/v1/credentials/:id`
- 工作流 Workflows：
  - GET `/api/v1/workflows?repository=org/repo`
  - POST `/api/v1/workflows`
  - GET `/api/v1/workflows/:name?repository=org/repo`
  - DELETE `/api/v1/workflows/:name?repository=org/repo`
- 模板 Templates：
  - POST `/api/v1/templates/:key/materialize` （生成并保存 YAML）
- 构建 Builds：
  - GET `/api/v1/builds`（分页/筛选）
  - POST `/api/v1/builds/trigger`
  - POST `/api/v1/builds/:id/restart`
  - DELETE `/api/v1/builds/:id`
  - GET `/api/v1/builds/:id/status`
  - GET `/api/v1/builds/:id/logs`
  - GET `/api/v1/builds/:id/logs/stream`（SSE）
  - Artifacts：GET 列表、POST 上传、GET 下载
- Webhooks：
  - POST `/webhooks/github|gitlab|bitbucket`
  - GET `/api/v1/webhooks/events`
  - Webhook 配置 CRUD：`/api/v1/webhooks/configs`（GET/POST/PUT/DELETE）

## 7. 运行与维护
- 启动：`swift run` 或 `docker compose up app`
- 迁移：`docker compose run migrate`（或 Vapor 命令）
- 目录结构：
  - `data/workflows` 工作流配置
  - `data/artifacts` 构建产物
  - `data/workspaces` 构建临时工作区
- 清理任务：后台定时清理过期工作区与产物，避免磁盘占满。
- 安全实践：
  - 强烈建议启用 Webhook HMAC 校验（生产环境默认开启）。
  - API Key 必填；下载/上传制品需校验。
  - 不在日志中输出密钥与敏感路径；必要时掩码。

## 8. 今后演进（在单体/SQLite前提下）
- 队列：增加失败重试、优先级、最大尝试次数与死信记录。
- 指标：增加 P50/P95 时延、失败原因分类、资源占用曲线。
- 审计：增加 `/api/v1/audit`（可选），前端操作事件上报。
- 备份：SQLite 文件定期备份与完整性校验；Artifacts 按策略存档或清理。

以上设计以单体、单租户与 SQLite 为边界进行取舍，兼顾易用与可维护。如需调整边界（例如引入 PostgreSQL 或多节点），需更新本说明并进行兼容性评估。