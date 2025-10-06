import NIOSSL
import Fluent
import FluentSQLiteDriver
import Leaf
import Vapor
import TaskHarborCore
import Logging

// configures your application
public func configure(_ app: Application) async throws {
    // uncomment to serve files from /Public folder
    // app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory))

    app.databases.use(DatabaseConfigurationFactory.sqlite(.file("db.sqlite")), as: .sqlite)

    app.migrations.add(CreateTodo())
    app.migrations.add(CreateBuild())
    app.migrations.add(CreateBuildJob())
    app.migrations.add(CreateBuildStep())
    app.migrations.add(CreateArtifact())

    app.views.use(.leaf)
    // 初始化 Subprocess、Engine、Queue（默认并发 3）
    // 支持自定义默认超时
    let defaultTimeout = TimeInterval(Int(ProcessInfo.processInfo.environment["BUILD_DEFAULT_TIMEOUT_SEC"] ?? "") ?? 3600)
    app.subprocessManager = SubprocessManager(logger: app.logger, defaultTimeout: defaultTimeout)
    app.buildEngine = BuildEngine(logger: app.logger, subprocess: app.subprocessManager)
    // 初始化日志管理器（阶段6）
    let logsRoot = URL(fileURLWithPath: app.directory.workingDirectory)
    app.logFiles = LogFileManager(baseDirectory: logsRoot)
    // 实时日志广播器
    app.logBroadcaster = LogBroadcaster()

    // 阶段7：安全与限流
    let rateLimit = Int(ProcessInfo.processInfo.environment["RATE_LIMIT"] ?? "") ?? 100
    let rateWindowSec = TimeInterval(Int(ProcessInfo.processInfo.environment["RATE_WINDOW_SEC"] ?? "") ?? 60)
    let limiter = RateLimiter(limit: rateLimit, windowSec: rateWindowSec)
    let apiKey = ProcessInfo.processInfo.environment["API_KEY"]
    app.middleware.use(APISecurityMiddleware(apiKey: apiKey, rateLimiter: limiter))

    // 阶段8：指标
    _ = app.metrics

    app.buildQueue = BuildQueue(maxConcurrentBuilds: 3) { req in
        // 从数据库获取 Build 以拿到 workflowName/environment，并更新状态与时间戳
        // 注意：这里运行在 actor 外部闭包，使用 Application 的 db 访问
        do {
            // 查询 Build
            guard let build = try await Build.find(req.id, on: app.db) else {
                app.logger.error("Build not found for id=\\(req.id)")
                return BuildResult(id: req.id, success: false)
            }
            // 标记 running
            build.status = BuildStatus.running.rawValue
            build.startedAt = Date()
            try await build.save(on: app.db)

            // 解析工作流（若文件不存在则退化为 echo）
            let spec = try await loadWorkflowSpec(app: app, repository: build.repository, workflow: build.workflowName)

            // 工作目录（默认 workingDirectory）
            let workDir = URL(fileURLWithPath: app.directory.workingDirectory)

            // 执行 + 统计耗时（带 Reporter：回填 DB 与日志）
            let startTs = Date()
            let reporter = BuildDBReporter(app: app, buildId: req.id)
            let (ok, err) = await app.buildEngine.run(spec: spec,
                                                       baseEnv: build.environment ?? [:],
                                                       workingDirectory: workDir,
                                                       reporter: reporter)
            let duration = Date().timeIntervalSince(startTs)

            // 回写状态
            build.status = ok ? BuildStatus.success.rawValue : BuildStatus.failed.rawValue
            build.completedAt = Date()
            if let err = err { build.errorMessage = err }
            try await build.save(on: app.db)

            // 指标：结果计数与耗时聚合
            if ok {
                await app.metrics.inc("builds_succeeded_total")
            } else {
                await app.metrics.inc("builds_failed_total")
            }
            await app.metrics.observeSeconds("build_duration_seconds", value: duration)

            return BuildResult(id: req.id, success: ok)
        } catch {
            app.logger.error("Runner error: \\(error.localizedDescription)")
            // 异常时也尝试回写 DB
            do {
                if let build = try await Build.find(req.id, on: app.db) {
                    build.status = BuildStatus.failed.rawValue
                    build.completedAt = Date()
                    build.errorMessage = error.localizedDescription
                    try await build.save(on: app.db)
                }
            } catch {
                app.logger.error("Fail to persist error state: \\(error.localizedDescription)")
            }
            return BuildResult(id: req.id, success: false)
        }
    }

    // 初始化 YAML 校验器（单例注入）
    app.yamlValidator = YAMLConfigurationManager()

    // register routes
    try routes(app)

    // 启动自愈：将 running 标记为 failed（重启后状态校准）
    Task {
        do {
            let running = try await Build.query(on: app.db)
                .filter(\Build.$status == BuildStatus.running.rawValue)
                .all()
            for b in running {
                b.status = BuildStatus.failed.rawValue
                b.completedAt = Date()
                b.errorMessage = "Recovered after restart"
                try await b.save(on: app.db)
            }
            app.logger.info("Recovered \(running.count) running builds to failed")
        } catch {
            app.logger.error("Recovery on boot failed: \(error.localizedDescription)")
        }
    }

    // Graceful shutdown: stop queue and subprocess manager
    app.lifecycle.use(AppResourcesLifecycle(appRef: app))
}

// MARK: - Workflow loading helper

private func sanitizeRepo(_ repo: String) -> String {
    var s = repo
    let bad = [":", "/", "\\\\", "@", " "]
    for token in bad { s = s.replacingOccurrences(of: token, with: "_") }
    return s
}

private func loadWorkflowSpec(app: Application, repository: String, workflow: String) async throws -> WorkflowSpec {
    // 路径：data/workflows/{repo_sanitized}/{workflow}.yaml
    let repoName = sanitizeRepo(repository)
    let base = URL(fileURLWithPath: app.directory.workingDirectory)
        .appendingPathComponent("data")
        .appendingPathComponent("workflows")
        .appendingPathComponent(repoName)
    let url = base.appendingPathComponent("\(workflow).yaml")

    // 若文件不存在则退化为单步 echo 工作流
    let fm = FileManager.default
    if !fm.fileExists(atPath: url.path) {
        // 若缺少工作流文件，优先按内置模板回退
        switch workflow.lowercased() {
        case "flutter-android":
            // 使用内置 Flutter Android 模板（可按需定制 options）
            let spec = TemplatesRegistry.make(.flutterAndroid, options: [
                "repoDir": "repo",
                "aabPath": "repo/build/app/outputs/bundle/release/app-release.aab"
            ])
            return spec
        default:
            // 回退为默认单步 echo
            let defaultYAML = """
            name: default
            jobs:
              build:
                name: build
                steps:
                  - name: echo
                    run: echo 'No workflow found, running default'
            """
            let vr = app.yamlValidator.validate(defaultYAML)
            if vr.valid {
                return try app.yamlValidator.parse(defaultYAML)
            } else {
                let msgs = vr.errors.map { $0.message }
                throw Abort(.badRequest, reason: "Invalid default workflow yaml: \(msgs.joined(separator: "; "))")
            }
        }
    }

    let data = try Data(contentsOf: url)
    guard let yaml = String(data: data, encoding: .utf8) else {
        throw Abort(.internalServerError, reason: "Workflow file encoding error")
    }
    let vr = app.yamlValidator.validate(yaml)
    if vr.valid {
        return try app.yamlValidator.parse(yaml)
    } else {
        let msgs = vr.errors.map { $0.message }
        throw Abort(.badRequest, reason: "Invalid workflow yaml: \(msgs.joined(separator: "; "))")
    }
}

struct AppResourcesLifecycle: LifecycleHandler {
    let appRef: Application
    func willBoot(_ application: Application) throws {}
    func didBoot(_ application: Application) throws {}

    func shutdown(_ application: Application) {
        Task {
            await appRef.buildQueue.shutdown()
            await appRef.subprocessManager.stop()
            appRef.logger.info("Resources stopped")
        }
    }
}

// MARK: - Application Storage

extension Application {
    private struct BuildQueueKey: StorageKey { typealias Value = BuildQueue }
    private struct YAMLValidatorKey: StorageKey { typealias Value = YAMLConfigurationManager }
    private struct SubprocessKey: StorageKey { typealias Value = SubprocessManager }
    private struct BuildEngineKey: StorageKey { typealias Value = BuildEngine }

    var buildQueue: BuildQueue {
        get {
            guard let value = self.storage[BuildQueueKey.self] else {
                fatalError("BuildQueue not configured. Set app.buildQueue in configure(_:)")
            }
            return value
        }
        set { self.storage[BuildQueueKey.self] = newValue }
    }

    var yamlValidator: YAMLConfigurationManager {
        get {
            guard let value = self.storage[YAMLValidatorKey.self] else {
                fatalError("YAMLConfigurationManager not configured. Set app.yamlValidator in configure(_:)")
            }
            return value
        }
        set { self.storage[YAMLValidatorKey.self] = newValue }
    }

    var subprocessManager: SubprocessManager {
        get {
            guard let value = self.storage[SubprocessKey.self] else {
                fatalError("SubprocessManager not configured. Set app.subprocessManager in configure(_:)")
            }
            return value
        }
        set { self.storage[SubprocessKey.self] = newValue }
    }

    var buildEngine: BuildEngine {
        get {
            guard let value = self.storage[BuildEngineKey.self] else {
                fatalError("BuildEngine not configured. Set app.buildEngine in configure(_:)")
            }
            return value
        }
        set { self.storage[BuildEngineKey.self] = newValue }
    }
}
