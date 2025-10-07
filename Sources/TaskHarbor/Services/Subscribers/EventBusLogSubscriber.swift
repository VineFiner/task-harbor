import Foundation
import TaskHarborCore
import Vapor

// 事件总线订阅的最小实现：默认仅记录日志，不改变现有 DB/广播/文件逻辑
struct EventBusLogSubscriber {
    let app: Application

    func handle(_ event: BuildEvent) {
        switch event {
        case .jobStarted(_, let jobName):
            app.logger.info("[BUS] jobStarted name=\(jobName)")
        case .jobFinished(_, let jobName, let ok):
            app.logger.info("[BUS] jobFinished name=\(jobName) ok=\(ok)")
        case .stepStarted(_, let name, let idx):
            app.logger.info("[BUS] stepStarted #\(idx) name=\(name)")
        case .stepFinished(_, let name, let idx, let ok, let code, _):
            app.logger.info("[BUS] stepFinished #\(idx) name=\(name) ok=\(ok) code=\(code)")
        case .artifactsProduced(_, let idx, let arts):
            app.logger.info("[BUS] artifacts #\(idx) count=\(arts.count)")
        case .buildStarted, .buildFinished, .stepOutputLine:
            // 目前 BuildEngine 未发 buildStarted/Finished 或输出行事件，先忽略
            break
        }
    }
}