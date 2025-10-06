# ``TaskHarbor``

基于 Vapor 的轻量级 CI 服务，提供：
- 构建触发与管理 API
- 工作流的上传/校验与解析
- 内置模板（如 flutter-android）生成与文件化
- Webhooks（GitHub/GitLab/Bitbucket，含验签）
- 指标导出与基础限流/鉴权
- 步骤级制品（artifacts）自动采集与登记

## 运行

- 运行模式：单体应用（单进程），默认 SQLite 存储 db.sqlite
- 环境变量（可选）：
  - `API_KEY`：为 `/api/` 前缀的接口启用 `X-API-Key` 鉴权
  - `RATE_LIMIT`、`RATE_WINDOW_SEC`：限流阈值与窗口
  - `BUILD_DEFAULT_TIMEOUT_SEC`：子进程默认超时
  - `GITHUB_WEBHOOK_SECRET`、`GITLAB_WEBHOOK_SECRET`、`BITBUCKET_WEBHOOK_SECRET`
- 数据库：默认 SQLite `db.sqlite`，可替换为 PostgreSQL/MySQL 驱动
- 目录：
  - 工作流：`data/workflows/{repo}/{workflow}.yaml`
  - 制品：`data/artifacts/{buildId}/`
  - 日志：由 `LogFileManager` 管理

## 路由与端点

- 健康检查：
  - `GET /health`、`/health/live`、`/health/ready`
- 指标：
  - `GET /metrics`：Prometheus 文本格式
- 构建：
  - `POST /api/v1/builds/trigger`：触发构建（传入 repository/branch/commit/workflow?/environment?）
  - `GET /api/v1/builds/:id/status`：查询实时状态
  - `GET /api/v1/builds/:id`：获取详情（jobs/steps/artifacts）
  - `GET /api/v1/builds/:id/logs?offset=&limit=`：读取聚合日志分片
  - `DELETE /api/v1/builds/:id`：取消
  - `POST /api/v1/builds/:id/restart`：在终态重启
  - `GET /api/v1/builds/:id/artifacts`：列出制品
  - `POST /api/v1/builds/:id/artifacts`：上传制品（multipart/form-data）
  - `GET /api/v1/builds/:id/artifacts/:artifactId/download`：下载
- 工作流：
  - `POST /api/v1/workflows`：上传/创建 workflow
  - `GET /api/v1/workflows/:name?repository=`：读取并解析工作流信息
  - `POST /api/v1/workflows/validate`：校验 YAML
- 模板：
  - `POST /api/v1/templates/:key/materialize`：将内置模板生成并保存为 YAML（key 例如：`flutter-android`）
- Webhooks：
  - `POST /webhooks/github|gitlab|bitbucket`（支持 HMAC/Token 验签）
- 回退策略：
  - 当找不到工作流文件且 workflowName 为 `flutter-android` 时，自动回退到内置模板执行

## 安全与限流

- ``APISecurityMiddleware`` 仅拦截 `/api/` 前缀：
  - IP 限流（支持 `X-Forwarded-For`）
  - 可选 `X-API-Key` 校验（配置 `API_KEY` 开启）

## 生命周期与资源

- 应用在 ``configure(_:)`` 中注入：
  - `app.subprocessManager`、`app.buildEngine`、`app.buildQueue`、`app.yamlValidator`、`app.metrics`、`app.logFiles`
- 启动自愈：将残留的 `running` 构建标记为 `failed`
- 停机：`AppResourcesLifecycle` 优雅停止队列与子进程管理器