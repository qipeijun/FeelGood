import Foundation

/// GitHub 手动发布工作流使用 v版本-build.构建号 作为标签。
public struct AppRelease: Decodable {
    public struct Asset: Decodable {
        let name: String
        let browser_download_url: URL
        let state: String
    }

    let tag_name: String
    let draft: Bool
    let body: String?
    let assets: [Asset]

    public struct Package {
        public let version: String
        public let build: Int
        public let url: URL
        public let notes: String

        public func isNewer(than version: String, build: Int) -> Bool {
            let lhs = self.version.split(separator: ".").compactMap { Int($0) }
            let rhs = version.split(separator: ".").compactMap { Int($0) }
            for index in 0..<max(lhs.count, rhs.count) {
                let left = index < lhs.count ? lhs[index] : 0
                let right = index < rhs.count ? rhs[index] : 0
                if left != right { return left > right }
            }
            return self.build > build
        }
    }

    public var package: Package? {
        guard !draft, tag_name.hasPrefix("v") else { return nil }
        let parts = String(tag_name.dropFirst()).components(separatedBy: "-build.")
        guard parts.count == 2, let build = Int(parts[1]), build > 0 else { return nil }
        let version = parts[0]
        let fields = version.components(separatedBy: ".")
        guard (2...3).contains(fields.count),
              fields.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) && Int($0) != nil }) else { return nil }
        let filename = "FeelGood-\(version)-\(build)-unsigned.ipa"
        let link = "https://github.com/qipeijun/FeelGood/releases/download/\(tag_name)/\(filename)"
        guard let asset = assets.first(where: {
            $0.name == filename && $0.state == "uploaded" && $0.browser_download_url.absoluteString == link
        }) else { return nil }
        let notes = (body ?? "").components(separatedBy: "\n\n版本号：")[0]
        let content = notes.hasPrefix("## 本次更新\n") ? String(notes.dropFirst("## 本次更新\n".count)) : notes
        return Package(version: version, build: build, url: asset.browser_download_url,
                       notes: content.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
