#if os(iOS)
import SwiftUI
import UIKit
import FeelingJournal

extension ComparisonChange {
    var tint: Color {
        guard let isImprovement else { return FGTheme.brand }
        return isImprovement ? FGTheme.feelingGreen : FGTheme.feelingCoral
    }
}

/// 极简琉璃：90% 无彩玻璃层次 + 10% 克制语义数据色。
enum FGTheme {
    private static func adaptive(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat(rgb >> 16) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255,
                alpha: 1
            )
        })
    }

    private static func adaptiveAlpha(_ darkWhite: CGFloat, _ darkAlpha: CGFloat,
                                      _ lightWhite: CGFloat, _ lightAlpha: CGFloat) -> Color {
        Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(white: darkWhite, alpha: darkAlpha)
            }
            return UIColor(white: lightWhite, alpha: lightAlpha)
        })
    }

    static let canvas = adaptive(0x07090F, 0xE7ECF4)
    static let surface = adaptive(0x16171C, 0xFFFFFF)
    static let surfaceSubtle = adaptive(0x1D1E24, 0xE2E6EE)

    /// 凹槽背景：深色为内凹熏黑透明层，浅色为极淡冷灰。
    static let recessFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0, green: 0, blue: 0, alpha: 0.28)
            : UIColor(red: 9/255, green: 11/255, blue: 16/255, alpha: 0.045)
    })

    /// 轻玻璃胶囊常规底色与激活态底色（iOS 17–25 降级态使用）。
    static let pillFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.07)
            : UIColor(white: 1, alpha: 0.58)
    })
    static let pillActiveFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.18)
            : UIColor(white: 1, alpha: 0.94)
    })

    /// 极细分割线与较强分割线。
    static let hairline = adaptiveAlpha(1, 0.09, 0.04, 0.08)
    static let hairlineStrong = adaptiveAlpha(1, 0.16, 0.04, 0.15)

    static let cardStroke = hairline
    static let cardTopHighlight = adaptiveAlpha(1, 0.22, 1, 0.98)
    static let cardMidHighlight = adaptiveAlpha(1, 0.08, 1, 0.55)
    static let cardBottomHighlight = adaptiveAlpha(1, 0.03, 0.04, 0.08)

    /// 文字三阶层次。
    static let inkSecondary = adaptiveAlpha(1, 0.60, 0.04, 0.56)
    static let inkTertiary = adaptiveAlpha(1, 0.36, 0.04, 0.35)

    /// 高对比度主色（深色纯白 / 浅色纯黑）及反色。
    static let brand = adaptive(0xFFFFFF, 0x0A0C10)
    static let onBrand = adaptive(0x090A0E, 0xFFFFFF)
    static let brandSoft = adaptiveAlpha(1, 0.11, 0.04, 0.075)

    /// 无彩柱图三阶灰阶。
    static let barLow = adaptiveAlpha(1, 0.22, 0.04, 0.14)
    static let barMid = adaptiveAlpha(1, 0.48, 0.04, 0.34)
    static let barHigh = adaptiveAlpha(1, 0.92, 0.04, 0.84)

    /// 克制的语义数据色（仅 10% 手术刀式点缀）。
    static let feelingGreen = adaptive(0x22C55E, 0x16A34A)
    static let feelingAmber = adaptive(0xEAB308, 0xCA8A04)
    static let feelingCoral = adaptive(0xF43F5E, 0xE11D48)
    static let moodCalm = inkSecondary
    static let cardiacRose = brand
    static let sleepDeep = brand
    static let sleepCore = barMid
    static let sleepREM = feelingGreen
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

    /// 压力四档与非档位数据状态语义色：非档位状态统一使用中性灰避免伪装为第五档。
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

/// 苹果物理动效参数：流畅自然、无多余回弹。
enum FGMotion {
    static let standard = Animation.spring(response: 0.28, dampingFraction: 0.94)
    static let snappy = Animation.spring(response: 0.22, dampingFraction: 0.90)
    static let tabSlide = Animation.spring(response: 0.26, dampingFraction: 0.88)
    static let drawer = Animation.spring(response: 0.32, dampingFraction: 0.88)
}

/// 立体丝绸流光画布：为上层 iOS 26/27 原生 Liquid Glass 提供柔和可折射的光影纹理；纯矢量绘制，120Hz 零掉帧。
struct FGSatinBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        ZStack {
            FGTheme.canvas
            if !opaque {
                Canvas { context, size in
                    let w = size.width
                    let h = size.height
                    let sx = w / 393
                    let sy = h / 852
                    if scheme == .dark {
                        drawDarkSatin(&context, w: w, h: h, sx: sx, sy: sy)
                    } else {
                        drawLightSatin(&context, w: w, h: h, sx: sx, sy: sy)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawDarkSatin(_ context: inout GraphicsContext, w: CGFloat, h: CGFloat, sx: CGFloat, sy: CGFloat) {
        let base = Color(red: 7/255, green: 9/255, blue: 15/255)
        let topGlow = Gradient(colors: [
            Color(red: 52/255, green: 58/255, blue: 92/255).opacity(0.82),
            base.opacity(0)
        ])
        context.fill(
            Path(CGRect(origin: .zero, size: CGSize(width: w, height: h))),
            with: .radialGradient(topGlow, center: CGPoint(x: w * 0.14, y: h * 0.16), startRadius: 0, endRadius: max(w, h) * 0.65)
        )

        let bottomGlow = Gradient(colors: [
            Color(red: 44/255, green: 50/255, blue: 80/255).opacity(0.75),
            base.opacity(0)
        ])
        context.fill(
            Path(CGRect(origin: .zero, size: CGSize(width: w, height: h))),
            with: .radialGradient(bottomGlow, center: CGPoint(x: w * 0.88, y: h * 0.78), startRadius: 0, endRadius: max(w, h) * 0.60)
        )

        let foldGradient = Gradient(stops: [
            .init(color: .white.opacity(0), location: 0),
            .init(color: Color(red: 222/255, green: 230/255, blue: 250/255).opacity(0.28), location: 0.48),
            .init(color: Color(red: 148/255, green: 158/255, blue: 192/255).opacity(0.11), location: 0.58),
            .init(color: base.opacity(0), location: 1)
        ])
        let edgeGradient = Gradient(stops: [
            .init(color: .white.opacity(0), location: 0),
            .init(color: .white.opacity(0.38), location: 0.50),
            .init(color: .white.opacity(0), location: 1)
        ])

        var band1 = Path()
        band1.move(to: CGPoint(x: -90 * sx, y: 245 * sy))
        band1.addCurve(to: CGPoint(x: 480 * sx, y: 145 * sy),
                       control1: CGPoint(x: 50 * sx, y: 115 * sy),
                       control2: CGPoint(x: 210 * sx, y: 335 * sy))
        band1.addLine(to: CGPoint(x: 480 * sx, y: 285 * sy))
        band1.addCurve(to: CGPoint(x: -90 * sx, y: 385 * sy),
                       control1: CGPoint(x: 210 * sx, y: 475 * sy),
                       control2: CGPoint(x: 50 * sx, y: 255 * sy))
        band1.closeSubpath()
        context.fill(band1, with: .linearGradient(foldGradient, startPoint: .zero, endPoint: CGPoint(x: w, y: h * 0.55)))

        var edge1 = Path()
        edge1.move(to: CGPoint(x: -90 * sx, y: 245 * sy))
        edge1.addCurve(to: CGPoint(x: 480 * sx, y: 145 * sy),
                       control1: CGPoint(x: 50 * sx, y: 115 * sy),
                       control2: CGPoint(x: 210 * sx, y: 335 * sy))
        context.stroke(edge1, with: .linearGradient(edgeGradient, startPoint: .zero, endPoint: CGPoint(x: w, y: 0)), lineWidth: 1.0)

        var band2 = Path()
        band2.move(to: CGPoint(x: -100 * sx, y: 675 * sy))
        band2.addCurve(to: CGPoint(x: 490 * sx, y: 505 * sy),
                       control1: CGPoint(x: 90 * sx, y: 535 * sy),
                       control2: CGPoint(x: 250 * sx, y: 715 * sy))
        band2.addLine(to: CGPoint(x: 490 * sx, y: 665 * sy))
        band2.addCurve(to: CGPoint(x: -100 * sx, y: 825 * sy),
                       control1: CGPoint(x: 250 * sx, y: 865 * sy),
                       control2: CGPoint(x: 90 * sx, y: 685 * sy))
        band2.closeSubpath()
        context.fill(band2, with: .linearGradient(foldGradient, startPoint: CGPoint(x: 0, y: h * 0.5), endPoint: CGPoint(x: w, y: h)))
    }

    private func drawLightSatin(_ context: inout GraphicsContext, w: CGFloat, h: CGFloat, sx: CGFloat, sy: CGFloat) {
        let topGlow = Gradient(colors: [
            Color(red: 206/255, green: 218/255, blue: 238/255).opacity(0.65),
            Color.white.opacity(0)
        ])
        context.fill(
            Path(CGRect(origin: .zero, size: CGSize(width: w, height: h))),
            with: .radialGradient(topGlow, center: CGPoint(x: w * 0.16, y: h * 0.18), startRadius: 0, endRadius: max(w, h) * 0.65)
        )

        let foldGradient = Gradient(stops: [
            .init(color: .white.opacity(0.12), location: 0),
            .init(color: .white.opacity(0.95), location: 0.48),
            .init(color: Color(red: 186/255, green: 200/255, blue: 222/255).opacity(0.32), location: 1)
        ])

        var band1 = Path()
        band1.move(to: CGPoint(x: -90 * sx, y: 240 * sy))
        band1.addCurve(to: CGPoint(x: 480 * sx, y: 160 * sy),
                       control1: CGPoint(x: 60 * sx, y: 120 * sy),
                       control2: CGPoint(x: 220 * sx, y: 340 * sy))
        band1.addLine(to: CGPoint(x: 480 * sx, y: 300 * sy))
        band1.addCurve(to: CGPoint(x: -90 * sx, y: 380 * sy),
                       control1: CGPoint(x: 220 * sx, y: 480 * sy),
                       control2: CGPoint(x: 60 * sx, y: 260 * sy))
        band1.closeSubpath()
        context.fill(band1, with: .linearGradient(foldGradient, startPoint: .zero, endPoint: CGPoint(x: w, y: h * 0.55)))

        var band2 = Path()
        band2.move(to: CGPoint(x: -100 * sx, y: 680 * sy))
        band2.addCurve(to: CGPoint(x: 490 * sx, y: 510 * sy),
                       control1: CGPoint(x: 90 * sx, y: 540 * sy),
                       control2: CGPoint(x: 250 * sx, y: 720 * sy))
        band2.addLine(to: CGPoint(x: 490 * sx, y: 660 * sy))
        band2.addCurve(to: CGPoint(x: -100 * sx, y: 820 * sy),
                       control1: CGPoint(x: 250 * sx, y: 860 * sy),
                       control2: CGPoint(x: 90 * sx, y: 680 * sy))
        band2.closeSubpath()
        context.fill(band2, with: .linearGradient(foldGradient, startPoint: CGPoint(x: 0, y: h * 0.5), endPoint: CGPoint(x: w, y: h)))
    }
}

/// 主琉璃 Bento 面板：iOS 26/27 原生 Liquid Glass 折射表面（硬件加速、零重阴影掉帧），iOS 17–25 优雅降级。
struct FGCard<Content: View>: View {
    var padding: CGFloat = 20
    var cornerRadius: CGFloat = 24
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = scheme == .dark
        let base = content()
            .monospacedDigit()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)

        if opaque {
            base
                .background(shape.fill(FGTheme.surface))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.32), lineWidth: 0.6))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26, *) {
                base
                    .glassEffect(
                        .regular.tint(dark
                                      ? Color(red: 14/255, green: 16/255, blue: 22/255).opacity(0.28)
                                      : Color.white.opacity(0.30)),
                        in: shape
                    )
            } else {
                fallbackCard(base, shape: shape, dark: dark)
            }
            #else
            fallbackCard(base, shape: shape, dark: dark)
            #endif
        }
    }

    private func fallbackCard<V: View>(_ base: V, shape: RoundedRectangle, dark: Bool) -> some View {
        let rim = [FGTheme.cardTopHighlight, FGTheme.cardMidHighlight, FGTheme.cardBottomHighlight]
        return base
            .background {
                shape.fill(.ultraThinMaterial)
                shape.fill(dark
                           ? Color(red: 20/255, green: 21/255, blue: 26/255).opacity(0.42)
                           : Color.white.opacity(0.50))
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: rim[0], location: 0),
                            .init(color: rim[1], location: 0.36),
                            .init(color: rim[2], location: 1)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.65
                )
            )
    }
}

/// 同心内凹玻璃槽（14pt 圆角）：深色真实内凹透明黑，浅色极淡灰，配极细边线。
struct FGRecess: View {
    var cornerRadius: CGFloat = 14
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(opaque ? FGTheme.surfaceSubtle : FGTheme.recessFill)
            .overlay(shape.strokeBorder(FGTheme.hairline, lineWidth: 0.5))
    }
}

/// 顶栏 36pt 圆形液态玻璃球（支持右上角更新微点）。
struct FGOrbButton: View {
    let icon: String
    var showDot: Bool = false
    var size: CGFloat = 36
    var accessibilityLabel: String
    let action: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        Button(action: action) {
            let label = Image(systemName: icon)
                .font(.system(size: size * 0.45, weight: .medium))
                .foregroundStyle(FGTheme.brand)
                .frame(width: size, height: size)
                .overlay(alignment: .topTrailing) {
                    if showDot {
                        Circle()
                            .fill(FGTheme.brand.opacity(0.90))
                            .frame(width: 5.5, height: 5.5)
                            .offset(x: -7, y: 7)
                    }
                }
            Group {
                if opaque {
                    label
                        .background(Circle().fill(FGTheme.surface))
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.32), lineWidth: 0.6))
                } else {
                    #if compiler(>=6.2)
                    if #available(iOS 26, *) {
                        label.glassEffect(.regular.interactive(), in: Circle())
                    } else {
                        label
                            .background(Circle().fill(.ultraThinMaterial))
                            .overlay(Circle().strokeBorder(FGTheme.cardMidHighlight, lineWidth: 0.6))
                    }
                    #else
                    label
                        .background(Circle().fill(.ultraThinMaterial))
                        .overlay(Circle().strokeBorder(FGTheme.cardMidHighlight, lineWidth: 0.6))
                    #endif
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Circle())
        }
        .buttonStyle(FGPressButtonStyle(scale: 0.93))
        .accessibilityLabel(accessibilityLabel)
    }
}

/// 页面顶部 Swiss / Apple 大标题头（用于不需要系统大标题的嵌入式场景）。
struct FGPageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 32, weight: .bold))
                    .tracking(-1.0)
                    .foregroundStyle(FGTheme.brand)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 13, weight: .medium))
                        .tracking(0.2)
                        .foregroundStyle(FGTheme.inkSecondary)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }
}

extension FGPageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = { EmptyView() }
    }
}

/// 极简液态玻璃胶囊分段器：iOS 26/27 启用 GlassEffectContainer + glassEffectID 液态形变滑块，旧版流畅降级。
struct FGSegmentedControl<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    var fullWidth: Bool = true
    var compact: Bool = false

    @Namespace private var indicatorNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *), !opaque {
            GlassEffectContainer(spacing: 2) {
                rowContent(useLiquidGlass: true)
            }
            .padding(3)
            .background(
                Capsule()
                    .fill(FGTheme.recessFill)
                    .overlay(Capsule().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
            )
        } else {
            rowContent(useLiquidGlass: false)
                .padding(2.5)
                .background(
                    Capsule()
                        .fill(opaque ? FGTheme.surfaceSubtle : FGTheme.recessFill)
                        .overlay(Capsule().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                )
        }
        #else
        rowContent(useLiquidGlass: false)
            .padding(2.5)
            .background(
                Capsule()
                    .fill(opaque ? FGTheme.surfaceSubtle : FGTheme.recessFill)
                    .overlay(Capsule().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
            )
        #endif
    }

    private func rowContent(useLiquidGlass: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let isSelected = selection == item
                Button {
                    guard selection != item else { return }
                    withAnimation(reduceMotion ? nil : FGMotion.tabSlide) {
                        selection = item
                    }
                } label: {
                    Text(title(item))
                        .font(.system(size: compact ? 11.5 : 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? FGTheme.brand : FGTheme.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, compact ? 10 : 12)
                        .padding(.vertical, compact ? 5.5 : 7.5)
                        .frame(maxWidth: fullWidth ? .infinity : nil)
                        .background {
                            if isSelected {
                                activeIndicator(useLiquidGlass: useLiquidGlass)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private func activeIndicator(useLiquidGlass: Bool) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *), useLiquidGlass {
            Capsule()
                .fill(Color.clear)
                .glassEffect(.regular.tint(FGTheme.brand.opacity(scheme == .dark ? 0.14 : 0.06)).interactive(), in: Capsule())
                .glassEffectID("segment-liquid-pill", in: indicatorNamespace)
        } else {
            fallbackIndicator
        }
        #else
        fallbackIndicator
        #endif
    }

    private var fallbackIndicator: some View {
        Capsule()
            .fill(opaque ? FGTheme.surface : FGTheme.pillActiveFill)
            .overlay(
                Capsule().strokeBorder(
                    scheme == .dark ? FGTheme.cardTopHighlight.opacity(0.55) : FGTheme.hairline,
                    lineWidth: 0.5
                )
            )
            .matchedGeometryEffect(id: "segment-pill", in: indicatorNamespace)
    }
}

/// 轻巧液态玻璃胶囊标签（iOS 26/27 原生 .glassEffect(.regular.interactive(), in: .capsule)）。
struct FGGlassPillLabel: View {
    let text: String
    var icon: String? = nil
    var active: Bool = false
    var compact: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let label = HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
            }
            Text(text)
                .font(.system(size: compact ? 12 : 12.5, weight: active ? .semibold : .medium))
                .tracking(0.15)
                .lineLimit(1)
        }
        .foregroundStyle(active ? FGTheme.brand : FGTheme.inkSecondary)
        .padding(.horizontal, compact ? 11 : 14)
        .padding(.vertical, compact ? 5.5 : 7.5)

        if opaque {
            label
                .background(Capsule().fill(active ? FGTheme.surfaceSubtle : FGTheme.surface))
                .overlay(Capsule().strokeBorder(Color.primary.opacity(active ? 0.45 : 0.25), lineWidth: 0.6))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26, *) {
                label
                    .glassEffect(
                        active
                            ? .regular.tint(FGTheme.brand.opacity(scheme == .dark ? 0.20 : 0.10)).interactive()
                            : .regular.interactive(),
                        in: Capsule()
                    )
            } else {
                fallbackPill(label)
            }
            #else
            fallbackPill(label)
            #endif
        }
    }

    private func fallbackPill<V: View>(_ label: V) -> some View {
        label
            .background {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(active ? FGTheme.pillActiveFill : FGTheme.pillFill)
            }
            .overlay(
                Capsule().strokeBorder(active ? FGTheme.cardTopHighlight : FGTheme.cardMidHighlight, lineWidth: 0.65)
            )
    }
}

/// 超大号 Rounded 主数字 + 轻量单位（支持数字变动过渡动画）。
struct FGHeroNumber: View {
    let number: String
    var unit: String? = nil
    var size: CGFloat = 34

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(number)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .tracking(-size * 0.032)
                .monospacedDigit()
                .foregroundStyle(FGTheme.brand)
                .contentTransition(.numericText())
            if let unit, !unit.isEmpty {
                Text(unit)
                    .font(.system(size: max(12, size * 0.38), weight: .regular))
                    .foregroundStyle(FGTheme.inkSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.68)
    }
}

/// 大小号混排的睡眠时长（如「7 小时 15 分」）。
struct FGDurationHero: View {
    let duration: TimeInterval
    var size: CGFloat = 32

    var body: some View {
        let parts = DurationFormat.components(duration) ?? (0, 0)
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            if parts.hours > 0 {
                Text("\(parts.hours)")
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .tracking(-size * 0.032)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("小时")
                    .font(.system(size: max(12, size * 0.40), weight: .regular))
                    .foregroundStyle(FGTheme.inkSecondary)
            }
            Text("\(parts.minutes)")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .tracking(-size * 0.032)
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(parts.hours > 0 ? "分" : "分钟")
                .font(.system(size: max(12, size * 0.40), weight: .regular))
                .foregroundStyle(FGTheme.inkSecondary)
        }
        .foregroundStyle(FGTheme.brand)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// 紧凑单行中文时长（用于 4 列统计槽与通栏对照，彻底杜绝半字换行）。
enum FGCompactFormat {
    static func duration(_ seconds: TimeInterval?) -> String {
        guard let parts = DurationFormat.components(seconds) else { return "暂无" }
        if parts.hours > 0 { return "\(parts.hours)时\(String(format: "%02d", parts.minutes))分" }
        return "\(parts.minutes)分"
    }

    static func comparisonValue(_ comparison: PeriodComparison?) -> String {
        guard let comparison, let avg = comparison.current.average else { return "暂无" }
        if comparison.metric == .sleep { return duration(avg) }
        if comparison.metric == .steps { return Int(avg.rounded()).formatted() }
        return comparison.valueText
    }
}

/// 极细竖线分割的通栏对照项数据结构。
struct FGDeltaItem: Identifiable {
    let id: String
    let label: String
    let value: String
    let tint: Color

    init(id: String? = nil, label: String, value: String, tint: Color = FGTheme.brand) {
        self.id = id ?? label
        self.label = label
        self.value = value
        self.tint = tint
    }
}

/// 极细竖线分割的水平对照条（支持可选顶部横线与窄屏自动防折行）。
struct FGDeltaStrip: View {
    let items: [FGDeltaItem]
    var topBordered: Bool = false
    var spread: Bool = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if topBordered {
                Rectangle()
                    .fill(FGTheme.hairline)
                    .frame(height: 0.5)
                    .padding(.bottom, 12)
            }
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items) { item in
                        itemLabel(item)
                    }
                }
            } else {
                HStack(spacing: spread ? 0 : 10) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            if spread { Spacer(minLength: 4) }
                            Rectangle()
                                .fill(FGTheme.hairlineStrong)
                                .frame(width: 0.8, height: 10)
                            if spread { Spacer(minLength: 4) }
                        }
                        itemLabel(item)
                    }
                }
                .frame(maxWidth: spread ? .infinity : nil, alignment: .leading)
            }
        }
        .monospacedDigit()
    }

    private func itemLabel(_ item: FGDeltaItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if !item.label.isEmpty {
                Text(item.label)
                    .foregroundStyle(FGTheme.inkSecondary)
            }
            Text(item.value)
                .fontWeight(.semibold)
                .foregroundStyle(item.tint)
        }
        .font(.system(size: 11.5))
        .lineLimit(1)
        .minimumScaleFactor(0.78)
    }
}

/// 窄列 Bento 卡内左右对齐的双行对照行。
struct FGBentoDeltaRow: View {
    let label: String
    let value: String
    var tint: Color = FGTheme.brand

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .foregroundStyle(FGTheme.inkSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .fontWeight(.semibold)
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .font(.system(size: 11.5))
        .monospacedDigit()
    }
}

/// Swiss 报刊级无套壳多列细线统计底栏（顶部细横线 + 列间细竖线）。
struct FGStatFooterGrid: View {
    struct Cell: Identifiable {
        let id: String
        let label: String
        let value: String
        let sublabel: String?
        let tint: Color

        init(label: String, value: String, sublabel: String? = nil, tint: Color = FGTheme.brand) {
            self.id = label
            self.label = label
            self.value = value
            self.sublabel = sublabel
            self.tint = tint
        }
    }

    let cells: [Cell]
    var topBordered: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            if topBordered {
                Rectangle()
                    .fill(FGTheme.hairline)
                    .frame(height: 0.5)
                    .padding(.bottom, 13)
            }
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(cells.enumerated()), id: \.element.id) { idx, cell in
                    if idx > 0 {
                        Rectangle()
                            .fill(FGTheme.hairline)
                            .frame(width: 0.6)
                            .padding(.vertical, 2)
                            .padding(.horizontal, 8)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(cell.label)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(FGTheme.inkTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(cell.value)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .tracking(-0.3)
                            .monospacedDigit()
                            .foregroundStyle(cell.tint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        if let sublabel = cell.sublabel {
                            Text(sublabel)
                                .font(.system(size: 10.5))
                                .foregroundStyle(FGTheme.inkTertiary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// 仅用于全新安装无本地缓存时的原位等高骨架占位（尊重减少动态效果）。
struct FGSkeletonBlock: View {
    var cornerRadius: CGFloat = 18
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(FGTheme.pillFill)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(FGTheme.hairline, lineWidth: 0.5)
            )
            .opacity(pulsing ? 0.45 : 0.90)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                    pulsing = true
                }
            }
            .accessibilityHidden(true)
    }
}

/// 双轨时间刻度轴节点：空心环代表客观测量（虚线代表折叠后台心率），纯实心点代表本人主观记录。
struct DualTrackNode: View {
    let track: TimelineTrack
    var accent: Color = FGTheme.inkSecondary
    var dashed: Bool = false

    var body: some View {
        ZStack {
            if track == .feeling {
                Circle()
                    .fill(FGTheme.brand)
                    .frame(width: 8, height: 8)
            } else {
                Circle()
                    .fill(FGTheme.canvas)
                    .frame(width: 8.5, height: 8.5)
                    .overlay {
                        if dashed {
                            Circle()
                                .stroke(accent, style: StrokeStyle(lineWidth: 1.4, dash: [2, 2]))
                        } else {
                            Circle()
                                .strokeBorder(accent, lineWidth: 1.5)
                        }
                    }
            }
        }
        .accessibilityHidden(true)
    }
}

/// 克制的语义胶囊标签。
struct SemanticBadge: View {
    let text: String
    var tint: Color = FGTheme.inkSecondary
    var isEmphasized: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: isEmphasized ? .semibold : .medium))
            .foregroundStyle(isEmphasized ? tint : FGTheme.inkSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(isEmphasized ? tint.opacity(0.12) : FGTheme.recessFill)
            )
            .overlay(
                Capsule()
                    .strokeBorder(isEmphasized ? tint.opacity(0.22) : FGTheme.hairline, lineWidth: 0.5)
            )
    }
}

/// 按下即微缩反馈的原生卡片按钮样式，尊重「减少动态效果」。
struct FGPressButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.982
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: configuration.isPressed)
    }
}

/// 玻璃仅用于悬浮控件；降低透明度优先于系统版本。
struct LiquidGlassChrome<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if opaque {
            content
                .background(shape.fill(FGTheme.surface))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.35), lineWidth: 0.6))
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
        let dark = scheme == .dark
        return content
            .background {
                shape.fill(.ultraThinMaterial)
                shape.fill(dark
                           ? Color(red: 22/255, green: 23/255, blue: 28/255).opacity(0.65)
                           : Color.white.opacity(0.72))
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [FGTheme.cardTopHighlight, FGTheme.cardMidHighlight, FGTheme.cardBottomHighlight],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.65
                )
            )
    }
}

/// iOS 26/27 滚动边缘柔化修饰符（滚动内容滑入顶部灵动岛和底部液态玻璃导航栏时自然羽化）。
struct FGSoftScrollEdgeModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            content.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

extension View {
    func fgLiquidGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(LiquidGlassChrome(shape: shape))
    }

    func fgSoftScrollEdges() -> some View {
        modifier(FGSoftScrollEdgeModifier())
    }
}

/// 28 天个人参考区间水平指示条。
struct BaselineGaugeBar: View {
    let gauge: BaselineGauge
    var tint: Color = FGTheme.feelingGreen

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let bandX = width * gauge.bandStart
            let bandW = max(8, width * (gauge.bandEnd - gauge.bandStart))
            let dotX = min(max(4.5, width * gauge.normalizedPosition), width - 4.5)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(FGTheme.hairline)
                    .frame(height: 4.5)

                Capsule()
                    .fill(tint.opacity(0.24))
                    .frame(width: bandW, height: 4.5)
                    .offset(x: bandX)

                Circle()
                    .fill(gauge.status == .within ? tint : FGTheme.feelingAmber)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(FGTheme.surface, lineWidth: 1.5))
                    .offset(x: dotX - 4.5)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 10)
        .accessibilityLabel("\(gauge.status.rawValue)，参考区间 \(Int(gauge.band.lower.rounded())) 至 \(Int(gauge.band.upper.rounded()))")
    }
}

/// 顶部 Liquid Glass 轻量完成反馈胶囊。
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
                .foregroundStyle(FGTheme.brand)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .fgLiquidGlass(in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - 全应用统一弹窗容器与底部安全区操作栏（ADR-0003）

/// 弹窗高度分级策略：取代一刀切的 .medium。
enum FGSheetDetentStyle {
    case compact      // 紧凑确认型：按内容自适应高度，允许上拉至 .large
    case comfortable  // 舒适编辑/浏览型：默认 76% 高度，支持上拉至 .large
}

/// 顶栏右上角统一的圆形关闭钮（iOS 26/27 原生 Liquid Glass 按钮，44pt 触控热区）。
struct FGSheetCloseButton: View {
    var label: String = "关闭"
    let action: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        Button(action: action) {
            let icon = Image(systemName: "xmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(FGTheme.inkSecondary)
                .frame(width: 32, height: 32)
            Group {
                if opaque {
                    icon
                        .background(Circle().fill(FGTheme.surfaceSubtle))
                        .overlay(Circle().strokeBorder(FGTheme.cardStroke, lineWidth: 0.6))
                } else {
                    #if compiler(>=6.2)
                    if #available(iOS 26, *) {
                        icon.glassEffect(.regular.interactive(), in: Circle())
                    } else {
                        icon
                            .background(Circle().fill(FGTheme.pillFill))
                            .overlay(Circle().strokeBorder(FGTheme.cardMidHighlight, lineWidth: 0.6))
                    }
                    #else
                    icon
                        .background(Circle().fill(FGTheme.pillFill))
                        .overlay(Circle().strokeBorder(FGTheme.cardMidHighlight, lineWidth: 0.6))
                    #endif
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(FGPressButtonStyle(scale: 0.92))
        .accessibilityLabel(label)
    }
}

/// 底部安全区吸附主操作按钮（深色纯白底黑字 / 浅色纯黑底白字）。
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
                    .font(.system(size: 15.5, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(isDisabled ? FGTheme.inkTertiary : FGTheme.onBrand)
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(isDisabled ? FGTheme.recessFill : FGTheme.brand)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(isDisabled ? FGTheme.hairline : Color.clear, lineWidth: 0.5)
            )
        }
        .buttonStyle(FGPressButtonStyle(scale: 0.985))
        .disabled(isDisabled)
    }
}

/// 底部安全区次操作轻量居中按钮。
struct FGSheetSecondaryButton: View {
    let title: String
    var role: ButtonRole? = nil
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(role == .destructive ? FGTheme.feelingCoral : FGTheme.inkSecondary)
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

/// 弹层共用右上角关闭入口与底部安全区操作栏（ADR-0003）。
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

    private var sheetTint: Color {
        scheme == .dark
            ? Color(red: 16/255, green: 17/255, blue: 22/255)
            : Color(red: 246/255, green: 248/255, blue: 252/255)
    }

    private var compactDetentHeight: CGFloat {
        let estimated = 56 + measuredContentHeight + measuredFooterHeight + 56
        return min(max(320, estimated), 640)
    }

    private var detents: Set<PresentationDetent> {
        switch detentStyle {
        case .compact:
            return [.height(compactDetentHeight), .large]
        case .comfortable:
            return [.fraction(0.76), .large]
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                content()
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, Footer.self == EmptyView.self ? 28 : 18)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: FGSheetContentHeightKey.self, value: proxy.size.height)
                        }
                    )
            }
            .fgSoftScrollEdges()
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                footerDock
            }
            .background(Color.clear)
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
        .tint(FGTheme.brand)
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
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(sheetTint.opacity(scheme == .dark ? 0.72 : 0.76))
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
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(
                    stops: [
                        .init(color: sheetTint.opacity(0), location: 0),
                        .init(color: sheetTint.opacity(0.84), location: 0.30),
                        .init(color: sheetTint.opacity(0.96), location: 0.60),
                        .init(color: sheetTint, location: 1.0)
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
