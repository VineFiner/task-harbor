import Foundation
import Vapor

public enum RepositoryPathResolver {
    // 统一仓库名清洗：防止路径穿越与非法字符
    public static func sanitize(_ repo: String) -> String {
        var s = repo
        let bad = [":", "/", "\\\\", "@", " "]
        for token in bad { s = s.replacingOccurrences(of: token, with: "_") }
        return s
    }

    // data/workflows/{repo_sanitized}
    public static func workflowsDir(app: Application, repo: String) -> URL {
        let sanitized = sanitize(repo)
        let base = URL(fileURLWithPath: app.directory.workingDirectory)
            .appendingPathComponent("data", isDirectory: true)
            .appendingPathComponent("workflows", isDirectory: true)
            .appendingPathComponent(sanitized, isDirectory: true)
        return base
    }
}