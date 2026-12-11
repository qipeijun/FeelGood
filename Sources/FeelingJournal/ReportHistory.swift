import Foundation
import CryptoKit

public struct ReportRevision: Codable, Equatable, Sendable {
    public let firstGeneratedAt: Date
    public let generatedAt: Date
    public let firstVersion: Int?
    public let version: Int
    public let count: Int
    fileprivate let signature: Data

    public var wasRecomputed: Bool { generatedAt != firstGeneratedAt }
}

public struct ReportHistory {
    private let file: LocalFile<[String: ReportRevision]>

    public init(fileURL: URL) { file = LocalFile(fileURL) }

    /// 仅保留生成信息和摘要指纹，任何旧报告的正文都由当前可读记录产生。
    public func reconcile<Input: Encodable>(
        key: String, version: Int, count: Int, input: Input, now: Date = Date()
    ) throws -> ReportRevision {
        var history = try file.load() ?? [:]
        let previous = history[key]
        let batch = UUID()
        let encoding = JSONEncoder()
        encoding.outputFormatting = .sortedKeys
        let signature = Data(SHA256.hash(data: try encoding.encode(input)))
        if let previous, previous.signature == signature, previous.version == version { return previous }
        let revision = ReportRevision(firstGeneratedAt: previous?.firstGeneratedAt ?? now,
                                      generatedAt: now, firstVersion: previous?.firstVersion ?? previous?.version ?? version,
                                      version: version, count: count, signature: signature)
        history[key] = revision
        try file.save(history)
        Diagnostics.event(previous == nil ? "报告生成" : "报告重算", batch: batch, count: count, version: version)
        return revision
    }
}
