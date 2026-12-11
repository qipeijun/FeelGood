import Foundation

public struct LocalFile<Value: Codable> {
    private let url: URL

    public init(_ url: URL) { self.url = url }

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
        try data.write(to: url, options: .atomic)
    }
}
