import Foundation
import TaskHarborCore

enum CredentialApplier {
    // 将凭证应用到仓库 URL（仅处理 https），行为与现有逻辑等价
    static func applyToURL(_ url: String, credential: Credential?) -> String {
        guard let cred = credential else { return url }
        guard url.hasPrefix("https://") else { return url }
        let rest = url.dropFirst("https://".count)
        switch CredentialType(rawValue: cred.type) ?? .token {
        case .token:
            if let token = cred.secret, !token.isEmpty {
                return "https://\(token)@\(rest)"
            }
            return url
        case .basic:
            if let u = cred.username, let p = cred.secret, !u.isEmpty {
                return "https://\(u):\(p)@\(rest)"
            }
            return url
        case .ssh:
            // 依赖宿主机 SSH 配置，此处不改 URL
            return url
        }
    }

    // 可选遮蔽（例如日志输出前）；简单规则：@ 前的凭证替换为 ****
    static func redactURL(_ url: String) -> String {
        guard let at = url.firstIndex(of: "@") else { return url }
        _ = url[..<at]
        if let schemeEnd = url.range(of: "://")?.upperBound {
            let scheme = url[..<schemeEnd]
            let redacted = scheme + "****"
            return redacted + String(url[at...])
        }
        return "****" + String(url[at...])
    }
}
