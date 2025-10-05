import Foundation

public struct WorkflowSpec: Codable, Sendable {
    public struct Job: Codable, Sendable {
        public struct Step: Codable, Sendable {
            public let name: String?
            public let run: String?
            public let uses: String?
            public let env: [String:String]?
            public let timeoutSeconds: Int?
        }
        public let name: String?
        public let needs: [String]?
        public let steps: [Step]
        public let env: [String:String]?
        public let timeoutSeconds: Int?
    }
    public let name: String
    public let jobs: [String: Job]
    public let env: [String:String]?
}

public struct WorkflowValidationError: Error, Sendable {
    public let message: String
    public let line: Int?
    public let column: Int?
    public init(_ message: String, line: Int? = nil, column: Int? = nil) {
        self.message = message
        self.line = line
        self.column = column
    }
}

public struct WorkflowValidationResult: Sendable {
    public let valid: Bool
    public let errors: [WorkflowValidationError]
}