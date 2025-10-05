import Vapor
import TaskHarborCore

struct BuildDetailResponse: Content {
    let id: UUID
    let repository: String
    let branch: String
    let commit: String
    let workflow: String
    let status: BuildStatus
    let environment: [String:String]
    let createdAt: Date?
    let updatedAt: Date?
    let startedAt: Date?
    let completedAt: Date?
    let errorMessage: String?
    let jobs: [BuildJobDTO]
    let artifacts: [ArtifactDTO]
}

struct BuildJobDTO: Content {
    let id: UUID
    let key: String
    let name: String?
    let status: String
    let startedAt: Date?
    let completedAt: Date?
    let errorMessage: String?
    let steps: [BuildStepDTO]
}

struct BuildStepDTO: Content {
    let id: UUID
    let index: Int
    let name: String?
    let run: String?
    let uses: String?
    let status: String
    let startedAt: Date?
    let completedAt: Date?
    let exitCode: Int?
    let errorMessage: String?
}

struct ArtifactDTO: Content {
    let id: UUID
    let name: String
    let path: String
    let contentType: String?
    let size: Int?
}