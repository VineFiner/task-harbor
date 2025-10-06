import Foundation
import Yams

public protocol YAMLConfigurationManaging {
    func parse(_ yaml: String) throws -> WorkflowSpec
    func validate(_ yaml: String) -> WorkflowValidationResult
}

public struct YAMLConfigurationManager: YAMLConfigurationManaging, Sendable {
    public init() {}

    public func parse(_ yaml: String) throws -> WorkflowSpec {
        let decoder = YAMLDecoder()
        return try decoder.decode(WorkflowSpec.self, from: yaml)
    }

    public func validate(_ yaml: String) -> WorkflowValidationResult {
        var errors: [WorkflowValidationError] = []

        // 基础解析
        let spec: WorkflowSpec
        do {
            spec = try parse(yaml)
        } catch {
            // 不依赖具体错误枚举，直接返回通用错误信息
            errors.append(.init(error.localizedDescription))
            return .init(valid: false, errors: errors)
        }

        // 语义校验
        if spec.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append(.init("name 不能为空"))
        }
        if spec.jobs.isEmpty {
            errors.append(.init("jobs 至少包含一个 job"))
        } else {
            for (jobName, job) in spec.jobs {
                if job.steps.isEmpty {
                    errors.append(.init("job \(jobName) 必须包含 steps"))
                }
                for (idx, step) in job.steps.enumerated() {
                    if step.run == nil && step.uses == nil {
                        errors.append(.init("job \(jobName) 的 step[\(idx)] 需要 run 或 uses 之一"))
                    }
                    if let arts = step.artifacts {
                        for (aidx, a) in arts.enumerated() {
                            let p = a.path.trimmingCharacters(in: .whitespacesAndNewlines)
                            if p.isEmpty {
                                errors.append(.init("job \(jobName) 的 step[\(idx)].artifacts[\(aidx)] 缺少 path"))
                            }
                        }
                    }
                }
                if let needs = job.needs {
                    for need in needs where spec.jobs[need] == nil {
                        errors.append(.init("job \(jobName) 的依赖 \(need) 未在 jobs 中定义"))
                    }
                }
            }
        }
        return .init(valid: errors.isEmpty, errors: errors)
    }
}