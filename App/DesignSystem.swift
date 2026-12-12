#if os(iOS)
import SwiftUI
import UIKit
import FeelingJournal

/// FeelGood 静谧温润视觉 Token：浅色暖雾瓷白画布 + 深色 OLED 曜石层次 + 低饱和宝石语义色。
enum FGTheme {
    /// 浅色暖雾瓷白 (#F6F5F2)，深色 OLED 纯黑 (#000000)。
    static let canvas = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0, green: 0, blue: 0, alpha: 1)
            : UIColor(red: 0.965, green: 0.961, blue: 0.949, alpha: 1)
    })

    /// 卡片主表面：浅色纯白，深色暖曜石炭灰 (#16171A)。
    static let surface = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.086, green: 0.090, blue: 0.102, alpha: 1)
            : UIColor(red: 1, green: 1, blue: 1, alpha: 1)
    })

    /// 次级凹槽与标签底色：浅色温石灰 (#F2F1EE)，深色微抬炭灰 (#202227)。
    static let surfaceSubtle = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.125, green: 0.133, blue: 0.153, alpha: 1)
            : UIColor(red: 0.949, green: 0.945, blue: 0.933, alpha: 1)
    })

    static let cardStroke = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.075)
            : UIColor(red: 0.12, green: 0.11, blue: 0.09, alpha: 0.065)
    })

    /// 顶部微光高光边，为卡片赋予克制的苹果原生光影层次。
    static let cardTopHighlight = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.145)
            : UIColor(white: 1, alpha: 0.92)
    })

    static let brand = Color.accentColor
    static let brandSoft = Color.accentColor.opacity(0.11)

    /// 温润陶红（自觉压力偏高 / 低落情绪），浅深双模式兼顾高级感与可读对比度。
    static let feelingCoral = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.933, green: 0.518, blue: 0.365, alpha: 1)
            : UIColor(red: 0.769, green: 0.318, blue: 0.176, alpha: 1)
    })

    /// 温润蜂蜜琥珀（压力一般 / 欠佳情绪 / 待确认午睡）。
    static let feelingAmber = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.918, green: 0.706, blue: 0.294, alpha: 1)
            : UIColor(red: 0.710, green: 0.463, blue: 0.094, alpha: 1)
    })

    /// 沉静鼠尾草玉绿（愉悦 / 压力较低 / 活动）。
    static let feelingGreen = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.322, green: 0.780, blue: 0.573, alpha: 1)
            : UIColor(red: 0.133, green: 0.482, blue: 0.345, alpha: 1)
    })

    /// 深夜靛蓝（深度睡眠）。
    static let sleepDeep = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.498, green: 0.525, blue: 0.933, alpha: 1)
            : UIColor(red: 0.173, green: 0.180, blue: 0.439, alpha: 1)
    })

    /// 柔和石板蓝（核心睡眠）。
    static let sleepCore = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.357, green: 0.573, blue: 0.898, alpha: 1)
            : UIColor(red: 0.180, green: 0.373, blue: 0.659, alpha: 1)
    })

    /// 冰川雾青（REM 睡眠）。
    static let sleepREM = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.400, green: 0.796, blue: 0.878, alpha: 1)
            : UIColor(red: 0.231, green: 0.612, blue: 0.722, alpha: 1)
    })

    /// 柔和暖陶（睡眠中清醒片段）。
    static let sleepAwake = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.933, green: 0.541, blue: 0.451, alpha: 1)
            : UIColor(red: 0.820, green: 0.420, blue: 0.329, alpha: 1)
    })

    /// 低饱和绛玫红（HRV / 静息心率 / 日心率）。
    static let cardiacRose = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.949, green: 0.392, blue: 0.502, alpha: 1)
            : UIColor(red: 0.761, green: 0.231, blue: 0.345, alpha: 1)
    })

    /// 温润石板灰蓝（平静情绪 / 精力一般）。
    static let moodCalm = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.588, green: 0.639, blue: 0.690, alpha: 1)
            : UIColor(red: 0.431, green: 0.478, blue: 0.525, alpha: 1)
    })

    static func color(for feeling: Feeling) -> Color {
        switch feeling {
        case .veryLowMood, .pressureHigh, .tired: return feelingCoral
        case .lowMood, .pressureMid: return feelingAmber
        case .calm, .energyMid: return moodCalm
        case .happy, .pressureLow: return feelingGreen
        case .veryHappy, .energetic: return brand
        }
    }

    static func color(for phase: SleepPhase) -> Color {
        switch phase {
        case .deep: return sleepDeep
        case .core, .asleep: return sleepCore
        case .rem: return sleepREM
        case .awake: return sleepAwake
        case .inBed: return Color.secondary
        }
    }

    /// 压力四档与非档位数据状态语义色：四档使用低饱和宝石色，数据状态统一使用中性灰蓝避免伪装为第五档。
    static func color(for badge: StressBadgeKind) -> Color {
        switch badge {
        case .tier(.relaxed): return feelingGreen
        case .tier(.steady): return brand
        case .tier(.elevated): return feelingAmber
        case .tier(.veryHigh): return feelingCoral
        case .validating, .accumulating, .unsuitable, .historical, .empty:
            return moodCalm
        }
    }

    static func color(for tier: StressTier) -> Color {
        color(for: .tier(tier))
    }
}

/// 苹果物理动效参数：默认临界阻尼，无冗余回弹。
enum FGMotion {
    static let standard = Animation.spring(response: 0.28, dampingFraction: 1.0)
    static let snappy = Animation.spring(response: 0.22, dampingFraction: 0.92)
    static let drawer = Animation.spring(response: 0.34, dampingFraction: 0.88)
}

/// 连续曲率圆角内容容器：纯色稳态表面 + 顶部微光渐变描边（零离屏模糊开销）。
struct FGCard<Content: View>: View {
    var padding: CGFloat = 18
    var cornerRadius: CGFloat = 24
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(FGTheme.surface)
                    .shadow(
                        color: colorScheme == .dark ? .clear : Color.black.opacity(0.032),
                        radius: 10, x: 0, y: 4
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [FGTheme.cardTopHighlight, FGTheme.cardStroke],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
            )
    }
}

/// 纯渐变顶部状态氛围光晕（无 .blur 离屏渲染，极低 GPU 能耗）。
struct FGAtmosphereBackdrop: View {
    let tint: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .top) {
            FGTheme.canvas.ignoresSafeArea()
            RadialGradient(
                colors: [
                    tint.opacity(colorScheme == .dark ? 0.16 : 0.085),
                    tint.opacity(colorScheme == .dark ? 0.05 : 0.025),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )
            .frame(height: 300)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
    }
}

/// 仅用于全新安装无本地缓存时的原位等高骨架占位（尊重减少动态效果）。
struct FGSkeletonBlock: View {
    var cornerRadius: CGFloat = 10
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(FGTheme.surfaceSubtle)
            .opacity(pulsing ? 0.45 : 0.92)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                    pulsing = true
                }
            }
            .accessibilityHidden(true)
    }
}

/// 双轨时间刻度轴节点：空心环代表客观测量，实心暖点代表本人主观记录。
struct DualTrackNode: View {
    let track: TimelineTrack
    var accent: Color = FGTheme.brand

    var body: some View {
        ZStack {
            if track == .feeling {
                Circle()
                    .fill(FGTheme.feelingCoral.opacity(0.18))
                    .frame(width: 16, height: 16)
                Circle()
                    .fill(FGTheme.feelingCoral)
                    .frame(width: 8.5, height: 8.5)
            } else {
                Circle()
                    .fill(FGTheme.canvas)
                    .frame(width: 10, height: 10)
                    .overlay(
                        Circle()
                            .strokeBorder(accent, lineWidth: 2.0)
                    )
            }
        }
        .accessibilityHidden(true)
    }
}

/// 克制的语义胶囊标签。
struct SemanticBadge: View {
    let text: String
    var tint: Color = .secondary
    var isEmphasized: Bool = false

    var body: some View {
        Text(text)
            .font(.caption.weight(isEmphasized ? .semibold : .medium))
            .foregroundStyle(isEmphasized ? tint : Color.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(isEmphasized ? tint.opacity(0.12) : FGTheme.surfaceSubtle)
            )
    }
}

/// 按下即微缩反馈的原生卡片按钮样式，尊重「减少动态效果」。
struct FGPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: configuration.isPressed)
    }
}

/// iOS 27 Liquid Glass 悬浮控制层修饰符（仅用于导航与轻量通知胶囊；支持旧系统与降低透明度降级）。
struct LiquidGlassChrome<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color? = nil

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(shape.fill(tint ?? FGTheme.surface))
                .overlay(shape.strokeBorder(FGTheme.cardStroke, lineWidth: 1))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26, *) {
                if let tint {
                    content.glassEffect(.regular.tint(tint).interactive(), in: shape)
                } else {
                    content.glassEffect(.regular.interactive(), in: shape)
                }
            } else {
                fallbackGlass(content)
            }
            #else
            fallbackGlass(content)
            #endif
        }
    }

    @ViewBuilder
    private func fallbackGlass(_ content: Content) -> some View {
        content
            .background {
                if let tint {
                    shape.fill(tint.gradient)
                } else {
                    shape.fill(.ultraThinMaterial)
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.24 : 0.85),
                            Color.white.opacity(colorScheme == .dark ? 0.06 : 0.12)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.10),
                radius: 14, x: 0, y: 6
            )
    }
}

extension View {
    func fgLiquidGlass<S: InsettableShape>(in shape: S, tint: Color? = nil) -> some View {
        modifier(LiquidGlassChrome(shape: shape, tint: tint))
    }

    /// 在支持的 iOS 26/27 系统上启用向下滚动自动微缩底部栏。
    @ViewBuilder
    func fgAdaptiveTabBarMinimize() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// 28 天个人参考区间水平指示条：直观呈现当前读数落在个人参考带的相对位置。
struct BaselineGaugeBar: View {
    let gauge: BaselineGauge
    var tint: Color = FGTheme.cardiacRose

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let bandX = width * gauge.bandStart
            let bandW = max(8, width * (gauge.bandEnd - gauge.bandStart))
            let dotX = min(max(4.5, width * gauge.normalizedPosition), width - 4.5)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(FGTheme.cardStroke)
                    .frame(height: 4.5)

                Capsule()
                    .fill(tint.opacity(0.26))
                    .frame(width: bandW, height: 4.5)
                    .offset(x: bandX)

                Circle()
                    .fill(gauge.status == .within ? tint : FGTheme.feelingAmber)
                    .frame(width: 9, height: 9)
                    .overlay(
                        Circle()
                            .strokeBorder(FGTheme.surface, lineWidth: 1.5)
                    )
                    .offset(x: dotX - 4.5)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 10)
        .accessibilityLabel("\(gauge.status.rawValue)，参考区间 \(Int(gauge.band.lower.rounded())) 至 \(Int(gauge.band.upper.rounded()))")
    }
}

/// 顶部 Liquid Glass 轻量完成反馈胶囊（可无缝重触发，尊重降低透明度与减少动态效果）。
struct FGToastBanner: View {
    let message: String
    var icon: String = "checkmark.circle.fill"
    var tint: Color = FGTheme.brand

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
            Text(message)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .fgLiquidGlass(in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - 全应用统一弹窗容器与底部安全区操作栏（ADR-0003）

/// 弹窗高度分级策略：取代一刀切的 .medium。
enum FGSheetDetentStyle {
    case compact      // 紧凑确认型：按内容自适应高度，允许上拉至 .large
    case comfortable  // 舒适编辑/浏览型：默认 72% 高度，支持上拉至 .large
}

/// 顶栏右上角统一的圆形浅底关闭钮（44pt 触控热区，视觉 30pt）。
struct FGSheetCloseButton: View {
    var label: String = "关闭"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(FGTheme.surfaceSubtle))
                .overlay(Circle().strokeBorder(FGTheme.cardStroke, lineWidth: 0.6))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(FGPressButtonStyle())
        .accessibilityLabel(label)
    }
}

/// 底部安全区吸附主操作按钮（整宽 52pt 连续圆角，单手拇指可达）。
struct FGSheetPrimaryButton: View {
    let title: String
    var icon: String? = nil
    var tint: Color = FGTheme.brand
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                }
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(isDisabled ? Color.secondary.opacity(0.32) : tint)
            )
        }
        .buttonStyle(FGPressButtonStyle())
        .disabled(isDisabled)
    }
}

/// 底部安全区次操作轻量居中按钮（排于主按钮下方，避免大字号并排挤压）。
struct FGSheetSecondaryButton: View {
    let title: String
    var role: ButtonRole? = nil
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(role == .destructive ? FGTheme.feelingCoral : .secondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct FGSheetContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

/// 全应用统一弹窗壳：静谧温润画布 + 顶栏单关闭钮 + 渐隐融合底部安全区操作栏 + 分级高度与防误关。
struct FGSheetContainer<Content: View, Footer: View>: View {
    let title: String
    var detentStyle: FGSheetDetentStyle = .comfortable
    var preventDismiss: Bool = false
    var closeLabel: String = "关闭"
    var onClose: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer

    @Environment(\.dismiss) private var dismiss
    @State private var measuredContentHeight: CGFloat = 340
    @State private var measuredFooterHeight: CGFloat = 0

    private var compactDetentHeight: CGFloat {
        // 顶栏（56pt）+ 内容高度 + 底部安全区栏高度 + 呼吸留白（28pt），限制在合理区间避免空白过多或过窄。
        let estimated = 56 + measuredContentHeight + measuredFooterHeight + 28
        return min(max(300, estimated), 580)
    }

    private var detents: Set<PresentationDetent> {
        switch detentStyle {
        case .compact:
            return [.height(compactDetentHeight), .large]
        case .comfortable:
            return [.fraction(0.72), .large]
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                content()
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 18)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: FGSheetContentHeightKey.self, value: proxy.size.height)
                        }
                    )
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                footerDock
            }
            .background(FGTheme.canvas.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    FGSheetCloseButton(label: closeLabel) {
                        if let onClose {
                            onClose()
                        } else {
                            dismiss()
                        }
                    }
                }
            }
        }
        .onPreferenceChange(FGSheetContentHeightKey.self) { height in
            if abs(height - measuredContentHeight) > 4 {
                measuredContentHeight = height
            }
        }
        .interactiveDismissDisabled(preventDismiss)
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(30)
        .presentationBackground(FGTheme.canvas)
    }

    @ViewBuilder
    private var footerDock: some View {
        if Footer.self != EmptyView.self {
            VStack(spacing: 6) {
                footer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(
                    stops: [
                        .init(color: FGTheme.canvas.opacity(0), location: 0),
                        .init(color: FGTheme.canvas.opacity(0.92), location: 0.24),
                        .init(color: FGTheme.canvas, location: 0.45),
                        .init(color: FGTheme.canvas, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .bottom)
            )
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { measuredFooterHeight = proxy.size.height }
                        .onChange(of: proxy.size.height) { _, newValue in
                            measuredFooterHeight = newValue
                        }
                }
            )
        }
    }
}

extension FGSheetContainer where Footer == EmptyView {
    init(
        title: String,
        detentStyle: FGSheetDetentStyle = .comfortable,
        preventDismiss: Bool = false,
        closeLabel: String = "关闭",
        onClose: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.detentStyle = detentStyle
        self.preventDismiss = preventDismiss
        self.closeLabel = closeLabel
        self.onClose = onClose
        self.content = content
        self.footer = { EmptyView() }
    }
}
#endif
