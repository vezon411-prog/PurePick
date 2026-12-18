import SwiftUI

/// 《留帧 PurePick》清冷雾面玻璃设计系统（Nordic Frosted Glass Design System）
enum PPTheme {
    // 核心清冷色板
    static let canvasTop = Color(red: 0.035, green: 0.050, blue: 0.075)      // #090D13 极夜冷岩
    static let canvasBottom = Color(red: 0.055, green: 0.078, blue: 0.112)   // #0E141D 深海冷雾
    static let glassTint = Color(red: 0.11, green: 0.15, blue: 0.21)         // 雾面冷灰蓝基底

    // 语义功能色（低饱和清冷调，清晰克制不刺眼）
    static let iceSilver = Color(red: 0.84, green: 0.90, blue: 0.96)         // #D6E6F5 清冷月白冰银（主操作强调）
    static let frostBlue = Color(red: 0.56, green: 0.75, blue: 0.92)         // #8FC0EB 冰晶冷蓝（冰盒/进度）
    static let keepMint = Color(red: 0.53, green: 0.82, blue: 0.76)          // #87D1C2 极光冷薄荷（保留）
    static let trashRose = Color(red: 0.88, green: 0.45, blue: 0.50)         // #E07380 雾玫瑰冷红（待删）
    static let compareMist = Color(red: 0.76, green: 0.84, blue: 0.94)       // #C2D6F0 银雾蓝（同刻对比）

    // 文字层级
    static let textPrimary = Color(red: 0.95, green: 0.97, blue: 0.99)       // #F2F7FC
    static let textSecondary = Color(red: 0.65, green: 0.72, blue: 0.80)     // #A6B8CC
    static let textMuted = Color(red: 0.45, green: 0.52, blue: 0.60)         // #738599
}

/// 全局清冷环境背景（极夜深灰蓝 + 顶部微弱冰雾漫反射光晕）
struct NordicCanvasBackground: View {
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [PPTheme.canvasTop, PPTheme.canvasBottom],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                colors: [
                    PPTheme.frostBlue.opacity(0.11),
                    Color.clear
                ],
                center: .top,
                startRadius: 10,
                endRadius: 360
            )
        }
        .ignoresSafeArea()
    }
}

/// 雾面磨砂玻璃卡片修饰器（含左上高光 0.6pt 折射边缘）
struct FrostedGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 22
    var rimOpacity: Double = 0.22

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(PPTheme.glassTint.opacity(0.46))
                    .background(
                        .ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(rimOpacity),
                                Color.white.opacity(0.06),
                                PPTheme.frostBlue.opacity(0.10)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            }
            .shadow(color: Color.black.opacity(0.26), radius: 14, x: 0, y: 6)
    }
}

extension View {
    func frostedGlassCard(cornerRadius: CGFloat = 22, rimOpacity: Double = 0.22) -> some View {
        modifier(FrostedGlassCardModifier(cornerRadius: cornerRadius, rimOpacity: rimOpacity))
    }
}
