import Vapor

public struct BuildTriggerRequest: Content {
    public let repository: String
    public let branch: String
    public let commit: String
    public let workflow: String?
    public let environment: [String: String]?
    public let profile: String?

    public init(repository: String, branch: String, commit: String, workflow: String? = nil, environment: [String: String]? = nil, profile: String? = nil) {
        self.repository = repository
        self.branch = branch
        self.commit = commit
        self.workflow = workflow
        self.environment = environment
        self.profile = profile
    }
}

public enum BuildStatus: String, Content {
    case queued, running, success, failed, cancelled
}

public struct BuildResponse: Content {
    public let buildId: UUID
    public let status: BuildStatus
    public let createdAt: Date
    public let queuePosition: Int?

    public init(buildId: UUID, status: BuildStatus, createdAt: Date, queuePosition: Int?) {
        self.buildId = buildId
        self.status = status
        self.createdAt = createdAt
        self.queuePosition = queuePosition
    }
}

public struct BuildProgress: Content {
    public let percent: Int

    public init(percent: Int) {
        self.percent = percent
    }
}

public struct BuildStatusResponse: Content {
    public let buildId: UUID
    public let status: BuildStatus
    public let progress: BuildProgress
    public let startedAt: Date?
    public let estimatedCompletion: Date?

    public init(buildId: UUID, status: BuildStatus, progress: BuildProgress, startedAt: Date?, estimatedCompletion: Date?) {
        self.buildId = buildId
        self.status = status
        self.progress = progress
        self.startedAt = startedAt
        self.estimatedCompletion = estimatedCompletion
    }
}

public struct LogResponse: Content {
    public let lines: [String]

    public init(lines: [String]) {
        self.lines = lines
    }
}