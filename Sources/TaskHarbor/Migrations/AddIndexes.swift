//import Fluent
//
//struct AddIndexes: AsyncMigration {
//    func prepare(on database: any Database) async throws {
//        // No-op: 索引与列优化在 SQLite 下暂不执行，避免重复增列导致的崩溃。
//        // 如需为生产库添加索引，请使用专用 SQL 迁移或面向具体数据库方言的实现。
//    }
//
//    func revert(on database: any Database) async throws {
//        // No-op
//    }
//}
