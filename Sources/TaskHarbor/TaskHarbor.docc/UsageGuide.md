# 使用指南

本文档演示从零开始使用 TaskHarbor 的完整流程，包括模板生成、触发构建、查看日志与下载制品，以及通过 Webhook 触发。

## 前置条件

- 已安装并运行服务
  - 构建与迁移：`swift build`、`swift run TaskHarbor migrate`
  - 启动服务：`swift run TaskHarbor serve`
- 可选环境变量：
  - `API_KEY`（开启 `/api/` 鉴权，使用请求头 `X-API-Key`）
  - `GITHUB_WEBHOOK_SECRET` 等（开启 Webhook 验签）
  - `BUILD_DEFAULT_TIMEOUT_SEC`（默认超时）

## 1. 生成内置模板（避免手写 YAML）

使用内置 `flutter-android` 模板生成工作流文件：

```
POST /api/v1/templates/flutter-android/materialize
Content-Type: application/json

{
  "repository": "demo/repo",
  "name": "default",
  "options": {
    "repoDir": "repo",
    "flutterTarURL": "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.22.2-stable.tar.xz",
    "aabPath": "repo/build/app/outputs/bundle/release/app-release.aab",
    "env:ANDROID_HOME": "/opt/android/sdk"
  }
}
```

生成文件位置：`data/workflows/demo/repo/default.yaml`

提示：
- 若未提前生成 YAML，且触发构建时 `workflow` 为 `flutter-android`，将自动回退到内置模板执行。

## 2. 触发构建

```
POST /api/v1/builds/trigger
Content-Type: application/json

{
  "repository": "demo/repo",
  "branch": "main",
  "commit": "abc123",
  "workflow": "default",
  "environment": {
    "CI": "true"
  }
}
```

返回的 `buildId` 用于后续查询。

## 3. 查询状态与查看日志

- 状态：
  ```
  GET /api/v1/builds/:id/status
  ```
- 聚合日志（分页）：
  ```
  GET /api/v1/builds/:id/logs?offset=0&limit=200
  ```

## 4. 产物（Artifacts）

- 列表：
  ```
  GET /api/v1/builds/:id/artifacts
  ```
- 下载：
  ```
  GET /api/v1/builds/:id/artifacts/:artifactId/download
  ```

说明：
- 若工作流步骤定义了 `artifacts`，构建成功后将自动复制到 `data/artifacts/{buildId}/` 并入库，可直接下载。

## 5. Webhook 触发

- GitHub：
  ```
  POST /webhooks/github
  Headers:
    X-Hub-Signature-256: sha256=...
  Body: GitHub push JSON
  ```
- GitLab：
  ```
  POST /webhooks/gitlab
  Headers:
    X-Gitlab-Token: <secret>
  Body: GitLab push JSON
  ```
- Bitbucket：
  ```
  POST /webhooks/bitbucket
  Headers:
    X-Hub-Signature: sha256=...
  Body: Bitbucket push JSON
  ```

提示：Webhook 触发后，会将构建请求入队并按工作流执行。

## 6. 常见问题

- 未找到工作流文件？
  - 使用模板端点生成，或将 `workflow` 设置为 `flutter-android` 以自动回退。
- 日志太多？
  - 使用 `offset/limit` 分页获取；或接入 SSE 实时流（可在后续版本提供）。
- 权限错误？
  - 为 `/api/` 请求添加 `X-API-Key`，并确认服务端配置了 `API_KEY`。