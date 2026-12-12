#if os(iOS)
import SwiftUI
import UIKit
import Observation
import FeelingJournal

/// 顶栏微点和设置共享同一次检查，只有服务端确认存在新版本才提示。
@MainActor @Observable
final class VersionCheck {
    static let shared = VersionCheck()
    let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
    private(set) var latest: AppRelease.Package?
    private(set) var checking = false
    private(set) var checked = false
    private(set) var error: String?

    var available: Bool {
        guard let latest, let build, !installed.isEmpty else { return false }
        return latest.isNewer(than: installed, build: build)
    }

    func check() async {
        guard !checking else { return }
        checking = true
        error = nil
        latest = nil
        defer { checking = false }
        do {
            var page = 1
            var newest: AppRelease.Package?
            while true {
                let url = URL(string: "https://api.github.com/repos/qipeijun/FeelGood/releases?per_page=100&page=\(page)")!
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
                request.setValue("FeelGood", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                guard http.statusCode == 200 else {
                    error = "检查更新失败（HTTP \(http.statusCode)），请稍后重试。"
                    return
                }
                let releases = try JSONDecoder().decode([AppRelease].self, from: data)
                for item in releases.compactMap(\.package) {
                    if let best = newest, !item.isNewer(than: best.version, build: best.build) { continue }
                    newest = item
                }
                if releases.count < 100 { break }
                page += 1
            }
            latest = newest
            checked = true
        } catch {
            if !Task.isCancelled { self.error = "检查更新失败：\(error.localizedDescription)" }
        }
    }
}

struct UpdateSettingsSection: View {
    private let check = VersionCheck.shared
    @State private var copied = false

    var body: some View {
        let installed = check.installed
        let build = check.build
        let available = check.available
        VStack(alignment: .leading, spacing: 12) {
            FGCard(padding: 16, cornerRadius: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("当前版本 · \(installed.isEmpty ? "未知" : installed)（构建 \(build.map(String.init) ?? "未知")）")
                        .font(.subheadline.weight(.semibold))
                    if let error = check.error {
                        Text(error).font(.caption).foregroundStyle(.secondary)
                    } else if check.checked && !check.checking && !available {
                        Text(check.latest == nil ? "暂无可下载的版本" :
                                (build == nil || installed.isEmpty ? "无法核对当前版本" : "当前已是最新版本"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        copied = false
                        Task { await check.check() }
                    } label: {
                        HStack(spacing: 6) {
                            if check.checking { ProgressView().controlSize(.small) }
                            Text(check.checking ? "正在检查…" : check.error == nil ? "检查更新" : "重试")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(FGTheme.brand)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7.5)
                        .background(Capsule().fill(FGTheme.pillActiveFill))
                        .overlay(Capsule().strokeBorder(FGTheme.cardTopHighlight, lineWidth: 0.6))
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.95))
                    .disabled(check.checking)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let latest = check.latest, available || (latest.version == installed && latest.build == build) {
                FGCard(padding: 16, cornerRadius: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(available ? "发现新版本" : "当前版本安装包")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.brand)
                            Spacer()
                            Text("\(latest.version)（构建 \(latest.build)）")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        if !latest.notes.isEmpty {
                            Text(latest.notes)
                                .font(.subheadline)
                        }
                        HStack(spacing: 10) {
                            Link(destination: latest.url) {
                                Text("下载未签名 IPA")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(FGTheme.onBrand)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(FGTheme.brand))
                            }
                            Button(copied ? "已复制地址" : "复制地址") {
                                UIPasteboard.general.string = latest.url.absoluteString
                                copied = true
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FGTheme.brand)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(FGTheme.brandSoft))
                        }
                        Text(latest.url.absoluteString)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                FGCard(padding: 16, cornerRadius: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("覆盖安装指引")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("用全能签导入下载的 IPA，沿用原签名团队和 Bundle ID，保留原应用并覆盖安装。安装后可在这里核对版本并查看之前的日记。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
#endif
