# TaskHarbor 最小 Runner 协议与实现草案

说明
- 目标：定义一个最小可用的“外部构建执行器（Runner/Agent）”协议与实现草案，使后端可派发任务、Runner 拉取并执行、回传日志与制品。
- 范围：草案，不影响当前单体应用现状；未来如引入外部执行器，可按此规范迭代。
- 原则：简单、可落地、易实现；优先 Pull（拉取）模式，HTTP + SSE；最小安全保障（Agent Token）。

角色与职责
- Coordinator（后端 TaskHarbor）：队列编排、任务派发、状态追踪、日志与制品接收。
- Runner/Agent（外部执行器）：拉取任务、执行步骤（子进程）、实时上报日志、上传制品、回报状态。

传输与模式
- 拉取任务：Runner 主动调用后端“claim/poll”接口；后端按照队列与标签匹配返回一个任务或空。
- 日志上报：Runner 使用“行式文本”HTTP POST（NDJSON）或 SSE 推送；最小版本用批量POST。
- 状态上报：Runner 在步骤间/结束后调用“report”接口变更任务状态。
- 制品上传：Runner 通过 multipart/form-data 上传文件。

安全
- Agent 注册：后端颁发 Agent Token（Bearer），绑定 AgentId + 能力标签（labels）。
- 请求鉴权：所有 Runner → 后端请求需携带 Authorization: Bearer <agent_token>。
- 任务授权：后端为每个任务生成 taskSecret（短期，HMAC），Runner 执行与上报需携带，以防越权。
- 失效与吊销：后端可吊销 Agent Token；Runner 心跳失败或长时间离线自动失效。

状态机
- pending → claimed → running → succeeded | failed | canceled
- 取消：Coordinator 可标记 canceled；Runner 接收后停止执行并回报 canceled。
- 重试：由 Coordinator 统一负责（Runner 不自发重试不重复领取）。

接口定义（草案）
- Agent
  - POST /api/v1/agents/register
    - req: { name, labels: string[], capacity: number }
    - resp: { agentId, token }
  - POST /api/v1/agents/:id/heartbeat
    - req: { timestamp, running: number, freeSlots: number }
    - resp: { ok: true }
- Task 拉取与声明
  - POST /api/v1/tasks/claim
    - headers: Authorization Bearer <token>
    - req: { agentId, labels: string[], capacityLeft: number }
    - resp: { taskId, taskSecret, repository, branch, commit, workflow, steps: Step[], env: Record<string,string> } | { none: true }
    - Step: { id, name, run: string, timeoutSec?: number, env?: Record<string,string> }
- 执行上报
  - POST /api/v1/tasks/:taskId/report
    - headers: Authorization + X-Task-Secret
    - req: { status: "running" | "succeeded" | "failed" | "canceled", stepId?: string, message?: string, error?: { code?: string, detail?: string } }
    - resp: { ok: true }
- 日志上报（最小版）
  - POST /api/v1/tasks/:taskId/logs
    - body: text/plain（按行追加），或 application/json NDJSON：{ ts, level, line }
    - resp: { ok: true }
- 制品上传
  - POST /api/v1/tasks/:taskId/artifacts/upload
    - headers: Authorization + X-Task-Secret
    - content-type: multipart/form-data; fields: file, name, contentType(optional)
    - resp: { artifactId, name, size }
- 取消感知
  - GET /api/v1/tasks/:taskId/cancelled
    - resp: { cancelled: boolean }

错误与重试
- Runner 对 5xx 进行指数退避重试（最多 5 次）；对 4xx 不重试，记录并回报 failed。
- 日志上报失败不阻塞执行，但需重试；确保至少一次传递（可能重复，后端需去重以 ts+seq）。

最小 Runner 执行流程（伪代码）
1. 注册与心跳
   - POST /agents/register → 保存 agentId/token
   - 每 30s POST /agents/:id/heartbeat { running, freeSlots }
2. 领取任务
   - POST /tasks/claim { agentId, labels } → 如果返回 none，sleep(2s) 再试
   - 如果返回 task，保存 taskSecret，进入执行
3. 执行步骤
   - POST /tasks/:id/report { status: "running" }
   - for step in steps:
     - 写入开始日志 "RUN step.name"
     - spawn child process: step.run（shell），附加 env 与超时
     - stdout/stderr 按行缓冲，每 500ms 批量 POST /tasks/:id/logs（或每 N 行）
     - 若取消：GET /tasks/:id/cancelled true → terminate child，report canceled
     - 完成：记录退出码，若非 0，report failed 并结束
   - 全部成功：report succeeded
4. 上传制品
   - 执行完成后扫描 workspace/artifacts，POST upload
5. 清理
   - 清理临时目录，回到任务拉取循环

最小实现草案（Swift，单文件示例轮廓）
- 说明：仅轮廓，非生产；建议使用 swift-argument-parser + URLSession；日志缓冲为简版。

```swift
// RunnerMain.swift (outline)
import Foundation

struct Config {
  let baseURL: URL
  let token: String
  let agentId: String
  let labels: [String]
}

func apiRequest(_ path: String, method: String = "POST", body: Data? = nil, token: String) async throws -> (Data, HTTPURLResponse) {
  var req = URLRequest(url: URL(string: path, relativeTo: baseURL)!)
  req.httpMethod = method
  req.addValue("application/json", forHTTPHeaderField: "Content-Type")
  req.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
  req.httpBody = body
  let (data, resp) = try await URLSession.shared.data(for: req)
  guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
  return (data, http)
}

func claimTask(cfg: Config) async throws -> TaskPayload? { /* POST /tasks/claim */ }
func reportStatus(taskId: String, secret: String, status: String, stepId: String? = nil, msg: String? = nil) async { /* POST /tasks/:id/report */ }
func postLogs(taskId: String, lines: [String]) async { /* POST /tasks/:id/logs */ }

@main
struct Runner {
  static func main() async {
    let cfg = Config(baseURL: URL(string: ProcessInfo.processInfo.environment["API_BASE"] ?? "http://localhost:8080")!,
                     token: ProcessInfo.processInfo.environment["AGENT_TOKEN"] ?? "",
                     agentId: ProcessInfo.processInfo.environment["AGENT_ID"] ?? "demo",
                     labels: ["swift", "macos"])
    while true {
      do {
        if let task = try await claimTask(cfg: cfg) {
          // execute steps (spawn /bin/zsh -lc step.run)
          // stream logs
          // upload artifacts
        } else {
          try await Task.sleep(nanoseconds: 2_000_000_000)
        }
      } catch {
        // backoff
        try? await Task.sleep(nanoseconds: 2_000_000_000)
      }
    }
  }
}
```

后端适配点（最小集）
- 新增 Agents 与 Tasks 相关路由与模型（SQLite 亦可）：
  - Agents: id, name, labels(json), token, lastHeartbeatAt, capacity
  - Tasks: id, status, repository, branch, commit, workflow, steps(json), taskSecret, agentId?, startedAt, completedAt
  - TaskLogs（可选）：taskId, ts, line
  - Artifacts：taskId, name, path, size
- 队列合作关系：
  - Coordinator 选择将 BuildQueue 的“执行”下沉为 Task，供 Runner claim；或仅在设定 profile 下才派发到 Runner。

最小消息示例
- claim resp
```json
{
  "taskId": "t_123",
  "taskSecret": "hmac_abc",
  "repository": "org/repo",
  "branch": "main",
  "commit": "abc123",
  "workflow": "default",
  "steps": [
    { "id": "s1", "name": "Checkout", "run": "git clone $REPO .", "timeoutSec": 300 },
    { "id": "s2", "name": "Build", "run": "swift build", "timeoutSec": 1200 }
  ],
  "env": { "REPO": "https://github.com/org/repo" }
}
```

演进建议（保持最小）
- 增加日志 SSE 上行以降低 POST 次数
- 任务幂等键与去重、取消/超时的严格语义
- Agent 能力标签用于匹配任务（如 os=macos, tool=android）

注：当前项目设计明确不引入外部执行器，此草案用于未来扩展准备，不影响现有单体实现。