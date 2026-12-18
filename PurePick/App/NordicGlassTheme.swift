import SwiftUI
import UIKit

/// 外观主题偏好（默认跟随系统：白天呈现纯正 App Store 通透亮白 + 苹果蓝，夜间自动切换纯净深色）
enum AppAppearanceMode: Int, CaseIterable, Identifiable {
    case system = 0
    case light = 1
    case dark = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Apple App Store & HIG 原生语义设计系统（基于 ios-hig-design 与 swiftui-liquid-glass 规范）
enum PPTheme {
    /// 不再强行覆盖 UITabBar / UINavigationBar 为深色黑底，100% 释放 iOS 26/27 原生悬浮液态玻璃状态栏与标签栏
    @MainActor
    static func configureSystemBarsOnce() {
        // 保持系统原生半透明模糊导航栏与 iOS 26 Liquid Glass TabBar 默认光学表现
    }

    // MARK: - Apple 原生语义色彩（自动适配浅色 App Store 白与深色模式，满足 WCAG >= 4.5:1）

    /// 页面主背景（浅色为 App Store 经典 #F2F2F7 分组浅灰白，深色为纯黑 #000000）
    static let pageBackground = Color(uiColor: .systemGroupedBackground)
    /// 卡片表面色（浅色为纯白 #FFFFFF，深色为 #1C1C1E）
    static let cardSurface = Color(uiColor: .secondarySystemGroupedBackground)
    /// 次级内嵌表面色
    static let elevatedSurface = Color(uiColor: .tertiarySystemGroupedBackground)
    /// 系统原生极细分割线
    static let separator = Color(uiColor: .separator)

    // 核心功能语义色（纯正 Apple App Store 系统色板）
    /// 主品牌强调色：App Store 经典苹果蓝 (#007AFF / #0A84FF)
    static let accentBlue = Color(uiColor: .systemBlue)
    /// 待定 / 稍后再看：苹果靛蓝/青蓝
    static let pendingIndigo = Color(uiColor: .systemIndigo)
    /// 保留 / 安全通过：苹果翠绿 (#34C759 / #30D158)
    static let keepGreen = Color(uiColor: .systemGreen)
    /// 删除 / 待删警示：苹果珊瑚红 (#FF3B30 / #FF453A)
    static let deleteRed = Color(uiColor: .systemRed)
    /// 警告 / 大体积提示：苹果活力橙
    static let warmOrange = Color(uiColor: .systemOrange)

    // 兼容语义别名（供全工程统一使用）
    static let iceSilver = accentBlue
    static let frostBlue = accentBlue
    static let keepMint = keepGreen
    static let trashRose = deleteRed

    // 文字层级（100% Apple HIG 原生语义 Label）
    static let textPrimary = Color(uiColor: .label)
    static let textSecondary = Color(uiColor: .secondaryLabel)
    static let textMuted = Color(uiColor: .tertiaryLabel)

    // MARK: - iOS 系统级丝滑弹簧动画预设

    /// 跟手灵动主弹簧（卡片归位、切换 Tab、浮层展开）
    static let springSmooth = Animation.spring(response: 0.34, dampingFraction: 0.82, blendDuration: 0.1)
    /// 干脆轻快微交互弹簧（按钮点击、徽章跳动、筛选切换）
    static let springSnappy = Animation.spring(response: 0.25, dampingFraction: 0.76, blendDuration: 0.05)
    /// 滑卡飞出物理弹性曲线
    static let cardThrowSpring = Animation.interpolatingSpring(stiffness: 310, damping: 27)
}

/// App Store 通透背景画布（纯净系统分组底色 + 顶部极淡苹果蓝柔光氛围）
struct NordicCanvasBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .top) {
            PPTheme.pageBackground

            LinearGradient(
                colors: [
                    PPTheme.accentBlue.opacity(colorScheme == .dark ? 0.10 : 0.055),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .center
            )
            .frame(height: 280)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// 沉浸式玻璃状态栏顶栏（遵循 swiftui-ui-patterns/top-bar.md 与 swiftui-liquid-glass：内容从毛玻璃状态栏下方丝滑穿过）
struct GlassStatusHeaderBar<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            content
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            Divider()
                .opacity(0.45)
        }
        .background(.ultraThinMaterial)
    }
}

/// App Store 风格卡片容器：浅色模式下纯白悬浮柔影，深色模式下精致分层，交互元素在 iOS 26+ 支持原生 Liquid Glass
struct AppStoreCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 20
    var useGlassMaterial: Bool = false
    var isInteractive: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if useGlassMaterial {
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(
                        isInteractive ? .regular.interactive() : .regular,
                        in: .rect(cornerRadius: cornerRadius)
                    )
            } else {
                content
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.07), radius: 14, x: 0, y: 5)
            }
        } else {
            content
                .background(
                    PPTheme.cardSurface,
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.045),
                            lineWidth: 0.5
                        )
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.055),
                    radius: 16,
                    x: 0,
                    y: 6
                )
        }
    }
}

/// App Store Today 卡片与主按钮丝滑阻尼按压动效（按下微缩至 0.968x 并伴随柔和弹性回弹）
struct NordicPrimaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var cornerRadius: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.965 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(
                reduceMotion ? .none : .spring(response: 0.24, dampingFraction: 0.72),
                value: configuration.isPressed
            )
    }
}

extension View {
    /// App Store 标准悬浮卡片
    func frostedGlassCard(cornerRadius: CGFloat = 20, rimOpacity: Double = 0.22, interactive: Bool = false) -> some View {
        modifier(AppStoreCardModifier(cornerRadius: cornerRadius, useGlassMaterial: false, isInteractive: interactive))
    }

    /// 悬浮液态毛玻璃控制栏（用于底部操作坞、状态栏胶囊、悬浮工具条）
    func floatingLiquidGlass(cornerRadius: CGFloat = 24, interactive: Bool = false) -> some View {
        modifier(AppStoreCardModifier(cornerRadius: cornerRadius, useGlassMaterial: true, isInteractive: interactive))
    }

    /// 照片画布上方的通透毛玻璃徽章（自适应照片明暗底色，始终清晰可读）
    func photoOverlayFrost(cornerRadius: CGFloat = 16, rimOpacity: Double = 0.22) -> some View {
        self
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.black.opacity(0.46))
                    .background(
                        .ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
            }
    }

    /// 列表行轻量卡片（保障数千张相册 120Hz 满帧滚动）
    func matteGlassRow(cornerRadius: CGFloat = 16, rimOpacity: Double = 0.16) -> some View {
        self
            .background(
                PPTheme.cardSurface,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.5)
            )
    }

    /// iOS 17+ 数字滚动翻页过渡动画（低版本平滑回退）
    @ViewBuilder
    func numericRollTransition() -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.numericText())
        } else {
            self
        }
    }

    /// iOS 17+ SF Symbol 丝滑变形替换动效
    @ViewBuilder
    func symbolReplaceTransition() -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.symbolEffect(.replace))
        } else {
            self
        }
    }
}
