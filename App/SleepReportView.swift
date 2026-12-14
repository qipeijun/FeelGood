#if os(iOS)
import SwiftUI
import FeelingJournal

/// 睡眠分享报告面板：支持单晚/周报/月报/改善记录，内置隐私过滤与极简琉璃海报导出。
struct SleepReportView: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var kind = SleepShare.Kind.night
    @State private var privacy = SleepShare.Privacy()
    @State private var heart = false
    @State private var variability = false
    @State private var readings: NightReadings?
    @State private var retry = 0

    private var lines: [String] {
        let period: SleepPeriod = switch kind {
        case .night: .week7
        case .week: .week
        case .month: .month
        case .change: .fortnight
        }
        let report = SleepTrend(index: data.sleepIndex, schedule: data.preferences.schedule,
                                ending: date, period: period, calendar: calendar)
        var metrics = [String]()
        if heart, let stats = readings?.heart { metrics.append("平均心率 \(Int(stats.average.rounded())) 次/分") }
        if variability, let stats = readings?.hrv { metrics.append("平均 HRV \(Int(stats.average.rounded())) 毫秒") }
        var feeling: String?
        if privacy.morning, case .answered(let answer, _) = try? data.wakingJournal.entry(on: date) {
            feeling = "晨起 · " + answer.label
        }
        var selection = privacy
        selection.measurements = heart || variability
        return SleepShare.lines(report, kind: kind, privacy: selection,
                                body: metrics.isEmpty ? nil : metrics.joined(separator: "\n"), feeling: feeling)
    }

    var body: some View {
        let content = lines
        VStack(alignment: .leading, spacing: 16) {
            FGSegmentedControl(
                items: SleepShare.Kind.allCases,
                selection: $kind,
                title: \.rawValue
            )

            if kind == .night {
                VStack(spacing: 0) {
                    privacyToggle("显示入睡和起床时间", isOn: $privacy.times)
                    Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 15)
                    privacyToggle("显示平均心率", isOn: $heart)
                    Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 15)
                    privacyToggle("显示平均 HRV", isOn: $variability)
                    Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 15)
                    privacyToggle("显示晨起感受", isOn: $privacy.morning)
                }
                .background(FGRecess(cornerRadius: 16))

                Text("默认隐藏敏感作息与身体数据，仅导出预览中可见的内容，缺测项自动省略。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FGTheme.inkTertiary)
                    .padding(.horizontal, 2)
            }

            if content.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("暂不可生成海报")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    Text(kind == .change
                         ? "近两周需至少 4 对同目标、同类日的记录，且平均缺口减少至少 1 分钟。"
                         : "所选范围暂无可分享的完整睡眠记录。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(FGTheme.inkSecondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(FGRecess(cornerRadius: 16))
            } else {
                SleepPoster(lines: content, scheme: scheme)
                    .id(content + [String(retry), scheme == .dark ? "d" : "l"])
                    .animation(reduceMotion ? nil : FGMotion.standard, value: content)
            }

            Button {
                retry += 1
            } label: {
                Text("重新生成预览")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: 38)
            }
            .buttonStyle(.plain)
        }
        .onChange(of: kind) {
            privacy = .init()
            heart = false
            variability = false
        }
        .task(id: "\(data.revision)/\(retry)/\(heart)/\(variability)/\(kind.rawValue)") {
            readings = nil
            guard kind == .night, heart || variability else { return }
            let result = await data.nightReadings(on: date, calendar: calendar)
            if !Task.isCancelled { readings = result }
        }
    }

    private func privacyToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(FGTheme.brand)
        }
        .tint(FGTheme.feelingGreen)
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
    }
}

private struct SleepPoster: View {
    let lines: [String]
    let scheme: ColorScheme
    @State private var image: Image?
    @State private var failed = false

    private var dark: Bool { scheme == .dark }

    var body: some View {
        VStack(spacing: 14) {
            if let image {
                image
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(dark ? 0.42 : 0.10), radius: 20, y: 10)
                    .accessibilityLabel(lines.joined(separator: "，"))

                ShareLink(item: image, preview: SharePreview("睡眠报告", image: image)) {
                    HStack(spacing: 7) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                        Text("分享这张图片")
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                    .foregroundStyle(FGTheme.onBrand)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(FGTheme.brand))
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.985))
            } else if failed {
                Text("图片生成失败，请点击下方重新生成")
                    .font(.system(size: 13))
                    .foregroundStyle(FGTheme.feelingAmber)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .background(FGRecess(cornerRadius: 16))
            } else {
                FGSkeletonBlock(cornerRadius: 24)
                    .frame(height: 220)
            }
        }
        .task {
            let renderer = ImageRenderer(content: poster)
            renderer.scale = 3
            renderer.isOpaque = true
            if let result = renderer.uiImage {
                image = Image(uiImage: result)
            } else {
                failed = true
            }
        }
    }

    private var poster: some View {
        let primaryInk: Color = dark ? .white : Color(red: 9/255, green: 11/255, blue: 16/255)
        let secondaryInk: Color = dark ? .white.opacity(0.62) : Color(red: 9/255, green: 11/255, blue: 16/255).opacity(0.58)
        let tertiaryInk: Color = dark ? .white.opacity(0.36) : Color(red: 9/255, green: 11/255, blue: 16/255).opacity(0.38)
        let ruleColor: Color = dark ? .white.opacity(0.11) : Color(red: 9/255, green: 11/255, blue: 16/255).opacity(0.09)

        return VStack(alignment: .leading, spacing: 18) {
            // 顶部品牌与分类眉标
            HStack(spacing: 6) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(secondaryInk)
                Text(lines.first ?? "睡眠报告")
                    .font(.system(size: 12, weight: .medium))
                    .tracking(0.3)
                    .foregroundStyle(secondaryInk)
                    .monospacedDigit()
                Spacer()
            }

            // 核心主读数行
            if lines.count > 1 {
                Text(lines[1])
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .tracking(-0.8)
                    .foregroundStyle(primaryInk)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 细线分隔的附证明细行
            if lines.count > 2 {
                VStack(alignment: .leading, spacing: 10) {
                    Rectangle().fill(ruleColor).frame(height: 0.6)
                    ForEach(Array(lines.dropFirst(2).enumerated()), id: \.offset) { _, item in
                        Text(item)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(secondaryInk)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            // 极简底部落款
            HStack {
                Text("FEELGOOD · 好状态")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(tertiaryInk)
                Spacer()
                Text("睡眠记录")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(tertiaryInk)
            }
            .padding(.top, 6)
        }
        .padding(26)
        .frame(width: 360, alignment: .leading)
        .background {
            if dark {
                ZStack {
                    Color(red: 7/255, green: 9/255, blue: 15/255)
                    RadialGradient(
                        colors: [
                            Color(red: 46/255, green: 54/255, blue: 86/255).opacity(0.68),
                            Color.clear
                        ],
                        center: .topLeading,
                        startRadius: 10,
                        endRadius: 310
                    )
                    RadialGradient(
                        colors: [
                            Color(red: 36/255, green: 42/255, blue: 68/255).opacity(0.45),
                            Color.clear
                        ],
                        center: .bottomTrailing,
                        startRadius: 10,
                        endRadius: 260
                    )
                }
            } else {
                LinearGradient(
                    colors: [
                        Color.white,
                        Color(red: 237/255, green: 241/255, blue: 248/255),
                        Color(red: 225/255, green: 231/255, blue: 242/255)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: dark
                            ? [.white.opacity(0.22), .white.opacity(0.06), .white.opacity(0.02)]
                            : [.white, .white.opacity(0.55), Color.black.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        // 分享平台可能把透明区域合成白色，圆角外也要铺满海报底色。
        .background(dark
                    ? Color(red: 7/255, green: 9/255, blue: 15/255)
                    : Color(red: 225/255, green: 231/255, blue: 242/255))
        .environment(\.colorScheme, scheme)
        .environment(\.dynamicTypeSize, .large)
    }
}
#endif
