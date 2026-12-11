#if os(iOS)
import SwiftUI
import UIKit
import FeelingJournal

/// FeelGood 苹果原生视觉 Token，浅色冷雾画布 + 深色 OLED 纯黑。
enum FGTheme {
    static let canvas = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0, green: 0, blue: 0, alpha: 1)
            : UIColor(red: 0.949, green: 0.953, blue: 0.969, alpha: 1)
    })

    static let surface = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 1)
            : UIColor(red: 1, green: 1, blue: 1, alpha: 1)
    })

    static let surfaceSubtle = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.145, green: 0.145, blue: 0.157, alpha: 1)
            : UIColor(red: 0.965, green: 0.970, blue: 0.980, alpha: 1)
    })

    static let cardStroke = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.08)
            : UIColor(red: 0.059, green: 0.090, blue: 0.165, alpha: 0.06)
    })

    static let brand = Color.accentColor
    static let brandSoft = Color.accentColor.opacity(0.13)

    static let feelingCoral = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.984, green: 0.573, blue: 0.235, alpha: 1)
            : UIColor(red: 0.918, green: 0.345, blue: 0.047, alpha: 1)
    })

    static let feelingAmber = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.984, green: 0.749, blue: 0.141, alpha: 1)
            : UIColor(red: 0.851, green: 0.467, blue: 0.024, alpha: 1)
    })

    static let feelingGreen = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.290, green: 0.871, blue: 0.502, alpha: 1)
            : UIColor(red: 0.086, green: 0.639, blue: 0.290, alpha: 1)
    })

    static let sleepDeep = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.506, green: 0.549, blue: 0.973, alpha: 1)
            : UIColor(red: 0.216, green: 0.188, blue: 0.639, alpha: 1)
    })

    static let sleepCore = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.039, green: 0.518, blue: 1, alpha: 1)
            : UIColor(red: 0, green: 0.478, blue: 1, alpha: 1)
    })

    static let sleepREM = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.404, green: 0.910, blue: 0.976, alpha: 1)
            : UIColor(red: 0.220, green: 0.741, blue: 0.973, alpha: 1)
    })

    static let sleepAwake = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.502, blue: 0.431, alpha: 1)
            : UIColor(red: 1, green: 0.420, blue: 0.341, alpha: 1)
    })

    static let cardiacRose = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.216, blue: 0.373, alpha: 1)
            : UIColor(red: 1, green: 0.176, blue: 0.333, alpha: 1)
    })

    static let moodCalm = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.580, green: 0.639, blue: 0.722, alpha: 1)
            : UIColor(red: 0.486, green: 0.557, blue: 0.627, alpha: 1)
    })

    static func color(for feeling: Feeling) -> Color {
        switch feeling {
        case .veryLowMood, .pressureHigh, .tired: feelingCoral
        case .lowMood, .pressureMid: feelingAmber
        case .calm, .energyMid: moodCalm
        case .happy, .pressureLow: feelingGreen
        case .veryHappy, .energetic: brand
        }
    }

    static func color(for phase: SleepPhase) -> Color {
        switch phase {
        case .deep: sleepDeep
        case .core, .asleep: sleepCore
        case .rem: sleepREM
        case .awake: sleepAwake
        case .inBed: Color.secondary
        }
    }
}

/// 苹果物理动效参数：默认临界阻尼，无冗余回弹。
enum FGMotion {
    static let standard = Animation.spring(response: 0.28, dampingFraction: 1.0)
    static let snappy = Animation.spring(response: 0.22, dampingFraction: 0.92)
    static let drawer = Animation.spring(response: 0.34, dampingFraction: 0.88)
}

/// 连续曲率圆角内容容器（稳定纯色表面，不叠加玻璃）。
struct FGCard<Content: View>: View {
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 22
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
                        color: colorScheme == .dark ? .clear : Color.black.opacity(0.035),
                        radius: 8, x: 0, y: 3
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(FGTheme.cardStroke, lineWidth: 0.5)
            )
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
                    .frame(width: 9, height: 9)
            } else {
                Circle()
                    .fill(FGTheme.canvas)
                    .frame(width: 10, height: 10)
                    .overlay(
                        Circle()
                            .strokeBorder(accent, lineWidth: 2.2)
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
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(isEmphasized ? tint.opacity(0.13) : FGTheme.surfaceSubtle)
            )
    }
}

/// 按下即微缩反馈的原生卡片按钮样式，尊重「减少动态效果」。
struct FGPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: configuration.isPressed)
    }
}

/// iOS 27 Liquid Glass 悬浮控制层修饰符（仅用于导航与操作按钮；支持旧系统与降低透明度降级）。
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
                            Color.white.opacity(colorScheme == .dark ? 0.28 : 0.88),
                            Color.white.opacity(colorScheme == .dark ? 0.06 : 0.14)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            )
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.48 : 0.14),
                radius: 16, x: 0, y: 8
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
            let dotX = min(max(4, width * gauge.normalizedPosition), width - 4)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(FGTheme.cardStroke)
                    .frame(height: 5)

                Capsule()
                    .fill(tint.opacity(0.24))
                    .frame(width: bandW, height: 5)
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
#endif
