#if os(iOS)
import SwiftUI
import UIKit
import FeelingJournal

/// 启动时检查公开发行记录，在「今天」右上角以紧凑原生图标入口呈现。
struct UpdateToolbar: ViewModifier {
    private let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    private let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
    @State private var latest: AppRelease.Package?
    @State private var checking = false
    @State private var checked = false
    @State private var error: String?
    @State private var presented = false
    @State private var copied = false

    private var available: Bool {
        guard let latest, let build else { return false }
        return latest.isNewer(than: installed, build: build)
    }

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    copied = false
                    presented = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 18, weight: .medium))
                        if available {
                            Circle()
                                .fill(FGTheme.brand)
                                .frame(width: 7, height: 7)
                                .offset(x: 2, y: -1)
                        }
                    }
                }
                .accessibilityLabel(available ? "有新版本可下载" : "版本更新")
            }
        }
        .task {
            if !checked { await check() }
        }
        .sheet(isPresented: $presented) {
            NavigationStack {
                List {
                    Section("当前版本") {
                        LabeledContent("已安装", value: "\(installed)（构建 \(build.map(String.init) ?? "未知")）")
                        Button(checking ? "正在检查…" : "检查更新") { Task { await check() } }
                            .disabled(checking)
                        if let error {
                            Text(error).foregroundStyle(.secondary)
                        } else if checked && !checking && !available {
                            Text(latest == nil ? "暂无可下载的版本" : "当前已是最新版本")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let latest, available || (latest.version == installed && latest.build == build) {
                        Section(available ? "发现新版本" : "当前版本安装包") {
                            LabeledContent("版本号", value: "\(latest.version)（构建 \(latest.build)）")
                            if !latest.notes.isEmpty { Text(latest.notes) }
                            Link("下载未签名 IPA", destination: latest.url)
                            Text(latest.url.absoluteString)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            Button(copied ? "已复制下载地址" : "复制下载地址") {
                                UIPasteboard.general.string = latest.url.absoluteString
                                copied = true
                            }
                        }
                        Section("覆盖安装指引") {
                            Text("用全能签导入下载的 IPA，沿用原签名团队和 Bundle ID，保留原应用并覆盖安装。安装后可在这里核对版本并查看之前的日记。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .navigationTitle("版本更新")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { presented = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationCornerRadius(28)
        }
    }

    @MainActor private func check() async {
        guard !checking else { return }
        checking = true
        error = nil
        copied = false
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
#endif
