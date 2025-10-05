import Vapor
import TaskHarborCore
import CryptoKit

struct WebhookController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let wh = routes.grouped("webhooks")
        wh.post("github", use: handleGitHub)
        wh.post("gitlab", use: handleGitLab)
        wh.post("bitbucket", use: handleBitbucket)
    }

    // MARK: - GitHub

    func handleGitHub(_ req: Request) async throws -> HTTPStatus {
        // 校验签名（可选：GITHUB_WEBHOOK_SECRET 未设置则跳过）
        let secret = ProcessInfo.processInfo.environment["GITHUB_WEBHOOK_SECRET"]
        if let secret, !secret.isEmpty {
            try verifyGitHubSignature(req: req, secret: secret)
        }

        struct GHRepo: Decodable { let full_name: String?; let html_url: String? }
        struct GHPayload: Decodable {
            let ref: String
            let after: String?
            let head_commit: GHHeadCommit?
            let repository: GHRepo
        }
        struct GHHeadCommit: Decodable { let id: String? }

        let payload = try req.content.decode(GHPayload.self)
        let branch = payload.ref.replacingOccurrences(of: "refs/heads/", with: "")
        let repo = payload.repository.full_name ?? payload.repository.html_url ?? "unknown"
        let commit = payload.after ?? payload.head_commit?.id ?? "unknown"

        try await triggerBuild(repository: repo, branch: branch, commit: commit, req: req)
        return .accepted
    }

    private func verifyGitHubSignature(req: Request, secret: String) throws {
        guard let sig = req.headers.first(name: "X-Hub-Signature-256"),
              let body = req.body.data
        else { throw Abort(.unauthorized, reason: "Missing signature or body") }

        // 期望格式 "sha256=HEX"
        let parts = sig.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0].lowercased() == "sha256" else {
            throw Abort(.unauthorized, reason: "Invalid signature format")
        }
        let key = SymmetricKey(data: Data(secret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(buffer: body), using: key)
        let expected = Data(mac).map { String(format: "%02x", $0) }.joined()
        // 常量时间比较
        if !constantTimeEqual(lhs: expected, rhs: parts[1]) {
            throw Abort(.unauthorized, reason: "Signature mismatch")
        }
    }

    // MARK: - GitLab

    func handleGitLab(_ req: Request) async throws -> HTTPStatus {
        let secret = ProcessInfo.processInfo.environment["GITLAB_WEBHOOK_SECRET"]
        if let secret, !secret.isEmpty {
            guard let token = req.headers.first(name: "X-Gitlab-Token"), token == secret else {
                throw Abort(.unauthorized, reason: "Invalid GitLab token")
            }
        }

        struct GLProject: Decodable { let git_http_url: String?; let path_with_namespace: String? }
        struct GLPayload: Decodable {
            let ref: String
            let checkout_sha: String?
            let after: String?
            let project: GLProject
        }

        let payload = try req.content.decode(GLPayload.self)
        let branch = payload.ref.replacingOccurrences(of: "refs/heads/", with: "")
        let repo = payload.project.path_with_namespace ?? payload.project.git_http_url ?? "unknown"
        let commit = payload.checkout_sha ?? payload.after ?? "unknown"

        try await triggerBuild(repository: repo, branch: branch, commit: commit, req: req)
        return .accepted
    }

    // MARK: - Bitbucket

    func handleBitbucket(_ req: Request) async throws -> HTTPStatus {
        // Bitbucket Cloud 常见为 X-Hub-Signature: sha256=...
        let secret = ProcessInfo.processInfo.environment["BITBUCKET_WEBHOOK_SECRET"]
        if let secret, !secret.isEmpty {
            try verifyGenericSha256Signature(headerName: "X-Hub-Signature", req: req, secret: secret)
        }

        struct BBUser: Decodable { let username: String? }
        struct BBRepo: Decodable { let full_name: String? }
        struct BBChangeTarget: Decodable { let hash: String?; let message: String? }
        struct BBChangeNew: Decodable { let name: String?; let target: BBChangeTarget? }
        struct BBChange: Decodable { let new: BBChangeNew? }
        struct BBPush: Decodable { let changes: [BBChange] }
        struct BBPayload: Decodable { let push: BBPush?; let repository: BBRepo?; let actor: BBUser? }

        let payload = try req.content.decode(BBPayload.self)
        let change = payload.push?.changes.first
        let branch = change?.new?.name ?? "unknown"
        let commit = change?.new?.target?.hash ?? "unknown"
        let repo = payload.repository?.full_name ?? "unknown"

        try await triggerBuild(repository: repo, branch: branch, commit: commit, req: req)
        return .accepted
    }

    private func verifyGenericSha256Signature(headerName: String, req: Request, secret: String) throws {
        guard let sig = req.headers.first(name: headerName),
              let body = req.body.data
        else { throw Abort(.unauthorized, reason: "Missing signature or body") }
        let parts = sig.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0].lowercased() == "sha256" else {
            throw Abort(.unauthorized, reason: "Invalid signature format")
        }
        let key = SymmetricKey(data: Data(secret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(buffer: body), using: key)
        let expected = Data(mac).map { String(format: "%02x", $0) }.joined()
        if !constantTimeEqual(lhs: expected, rhs: parts[1]) {
            throw Abort(.unauthorized, reason: "Signature mismatch")
        }
    }

    // MARK: - Helpers

    private func triggerBuild(repository: String, branch: String, commit: String, req: Request) async throws {
        // 入库 Build 并入队
        let build = Build()
        build.repository = repository
        build.branch = branch
        build.commit = commit
        build.workflowName = "default"
        build.status = BuildStatus.queued.rawValue
        try await build.save(on: req.db)

        await req.application.metrics.inc("builds_triggered_total")

        let id = try build.requireID()
        let queue = req.application.buildQueue
        _ = await queue.enqueue(.init(id: id, repository: repository, branch: branch, commit: commit))
    }

    private func constantTimeEqual(lhs: String, rhs: String) -> Bool {
        let la = Array(lhs.utf8)
        let lb = Array(rhs.utf8)
        if la.count != lb.count { return false }
        var diff: UInt8 = 0
        for i in 0..<la.count { diff |= la[i] ^ lb[i] }
        return diff == 0
    }
}