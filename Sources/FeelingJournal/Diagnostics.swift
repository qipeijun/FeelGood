import Foundation
import OSLog

public enum Diagnostics {
    private static let logger = Logger(subsystem: "com.qipeijun.feelgood", category: "DataFlow")

    /// 批次标识仅用于一次操作的日志关联。记录数用于定位重试与去重问题。
    public static func event(_ phase: String, batch: UUID, count: Int = 0, version: Int = 0) {
        logger.info("\(phase, privacy: .public) batch=\(batch.uuidString, privacy: .public) count=\(count, privacy: .public) version=\(version, privacy: .public)")
    }

    public static func failure(_ phase: String, batch: UUID, error: Error) {
        let details = error as NSError
        logger.error("\(phase, privacy: .public) batch=\(batch.uuidString, privacy: .public) domain=\(details.domain, privacy: .public) code=\(details.code, privacy: .public)")
    }
}
