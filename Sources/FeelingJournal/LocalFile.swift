import Foundation

public struct LocalFile<Value: Codable>: Sendable {
    private let url: URL
    private let protected: Bool

    public init(_ url: URL, protected: Bool = false) {
        self.url = url
        self.protected = protected
    }

    public func load() throws -> Value? {
        do {
            return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    public func save(_ value: Value) throws {
        let data = try JSONEncoder().encode(value)
        var directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        #if os(iOS) || os(watchOS)
        let options: Data.WritingOptions = protected ? [.atomic, .completeFileProtection] : .atomic
        #else
        let options: Data.WritingOptions = .atomic
        #endif
        try data.write(to: url, options: options)
    }
}
