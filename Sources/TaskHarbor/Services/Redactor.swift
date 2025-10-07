import Foundation

final class Redactor {
    private let keys: [String]
    private let patterns: [NSRegularExpression]

    init(envKeys: [String]) {
        self.keys = envKeys
        // 常见 token/secret 正则（可扩展）
        let regs = [
            #"(?i)bearer\s+[A-Za-z0-9\-\._=:/\+]{10,}"#,
            #"AKIA[0-9A-Z]{16}"#,
            #"(?:-----BEGIN(?:.*?)PRIVATE KEY-----)[\s\S]+?(?:-----END(?:.*?)PRIVATE KEY-----)"#
        ]
        self.patterns = regs.compactMap { try? NSRegularExpression(pattern: $0, options: []) }
    }

    func redact(_ text: String) -> String {
        var redacted = text
        for k in keys {
            if !k.isEmpty {
                redacted = redacted.replacingOccurrences(of: k, with: "***", options: .caseInsensitive)
            }
        }
        for re in patterns {
            let range = NSRange(location: 0, length: (redacted as NSString).length)
            redacted = re.stringByReplacingMatches(in: redacted, options: [], range: range, withTemplate: "***")
        }
        return redacted
    }
}