#if os(iOS)
import SwiftUI
import UIKit
import FeelingJournal

extension ComparisonChange {
    var tint: Color {
        guard let isImprovement else { return .secondary }
        return isImprovement ? FGTheme.feelingGreen : FGTheme.feelingAmber
    }
}

/// 极简琉璃：内容层无彩，颜色只承载有含义的数据。
enum FGTheme {
    private static func adaptive(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let canvas = adaptive(0x08090D, 0xE8ECF2)
    static let surface = adaptive(0x16171C, 0xFFFFFF)
    static let surfaceSubtle = adaptive(0x232429, 0xE2E5EB)
    static let cardStroke = Color.primary.opacity(0.08)
    static let cardTopHighlight = Color(uiColor: UIColor { traits in
        UIColor(white: 1, alpha: traits.userInterfaceStyle == .dark ? 0.18 : 0.98)
    })
    static let brand = adaptive(0xFFFFFF, 0x0A0C10)
    static let onBrand = adaptive(0x090A0E, 0xFFFFFF)
    static let brandSoft = brand.opacity(0.11)
    static let feelingGreen = adaptive(0x22C55E, 0x16A34A)
    static let feelingAmber = adaptive(0xEAB308, 0xCA8A04)
    static let feelingCoral = adaptive(0xF43F5E, 0xE11D48)
    static let moodCalm = Color.secondary
    static let cardiacRose = brand
    static let sleepDeep = brand
    static let sleepCore = brand.opacity(0.62)
    static let sleepREM = brand.opacity(0.36)
    static let sleepAwake = feelingAmber

    static func color(for feeling: Feeling) -> Color {
        switch feeling {
        case .veryLowMood, .pressureHigh, .tired: return feelingCoral
        case .lowMood, .pressureMid: return feelingAmber
        case .calm, .energyMid: return moodCalm
        case .happy: return brand
        case .veryHappy, .pressureLow, .energetic: return feelingGreen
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

/// 静态弧带只绘制一次背景层，不叠加离屏模糊。
struct FGSatinBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        ZStack {
            FGTheme.canvas
            if !opaque {
                Canvas { context, size in
                    let w = size.width, h = size.height
                    var ribbon = Path()
                    ribbon.move(to: CGPoint(x: 0, y: h * 0.05))
                    ribbon.addCurve(to: CGPoint(x: w, y: h * 0.74),
                                    control1: CGPoint(x: w * 0.88, y: h * 0.15),
                                    control2: CGPoint(x: w * 0.20, y: h * 0.61))
                    ribbon.addLine(to: CGPoint(x: w, y: h * 0.88))
                    ribbon.addCurve(to: CGPoint(x: 0, y: h * 0.05),
                                    control1: CGPoint(x: -w * 0.14, y: h * 0.59),
                                    control2: CGPoint(x: w * 0.85, y: h * 0.19))
                    context.fill(ribbon, with: .linearGradient(
                        Gradient(colors: [.clear, .white.opacity(scheme == .dark ? 0.09 : 0.66), .clear]),
                        startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct FGCard<Content: View>: View {
    var padding: CGFloat = 18
    var cornerRadius: CGFloat = 24
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = scheme == .dark
        let rim = dark
            ? [Color.white.opacity(0.18), .white.opacity(0.075), .white.opacity(0.03)]
            : [Color.white.opacity(0.98), .white.opacity(0.55), .black.opacity(0.075)]
        content()
            .monospacedDigit()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if opaque {
                    shape.fill(FGTheme.surface)
                } else {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(dark ? Color(red: 20/255, green: 21/255, blue: 26/255).opacity(0.62)
                                    : Color.white.opacity(0.68))
                }
            }
            .overlay {
                if opaque {
                    shape.strokeBorder(Color.primary.opacity(0.35), lineWidth: 0.5)
                } else {
                    shape.strokeBorder(LinearGradient(colors: rim, startPoint: .top, endPoint: .bottom),
                                       lineWidth: 0.5)
                }
            }
    }
}

struct FGRecess: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(opaque ? FGTheme.surfaceSubtle : FGTheme.brand.opacity(0.045))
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

/// 玻璃仅用于悬浮控件；降低透明度优先于系统版本。
struct LiquidGlassChrome<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        if opaque {
            content.background(shape.fill(FGTheme.surface))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.35), lineWidth: 0.5))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26, *) {
                content.glassEffect(.regular.interactive(), in: shape)
            } else {
                fallbackGlass(content)
            }
            #else
            fallbackGlass(content)
            #endif
        }
    }

    private func fallbackGlass(_ content: Content) -> some View {
        content
            .background(shape.fill(.ultraThinMaterial))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [FGTheme.cardTopHighlight, FGTheme.cardStroke],
                               startPoint: .top, endPoint: .bottom), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.1), radius: 12, y: 5)
    }
}

extension View {
    func fgLiquidGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(LiquidGlassChrome(shape: shape))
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
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(isDisabled ? Color.secondary : FGTheme.onBrand)
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(isDisabled ? FGTheme.surfaceSubtle : FGTheme.brand)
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

/// 弹层共用右上角关闭入口与底部安全区操作栏。
struct FGSheetContainer<Content: View, Footer: View>: View {
    let title: String
    var detentStyle: FGSheetDetentStyle = .comfortable
    var preventDismiss: Bool = false
    var closeLabel: String = "关闭"
    var onClose: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme
    @State private var confirmDiscard = false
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
            .background(Color.clear)
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    FGSheetCloseButton(label: closeLabel) {
                        if let onClose {
                            onClose()
                        } else if preventDismiss {
                            confirmDiscard = true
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
        .presentationBackground {
            if opaque {
                FGTheme.surface
            } else {
                Rectangle().fill(.ultraThinMaterial)
                    .overlay(FGTheme.canvas.opacity(scheme == .dark ? 0.90 : 0.93))
            }
        }
        .confirmationDialog("放弃未保存的修改？", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("放弃修改", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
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
