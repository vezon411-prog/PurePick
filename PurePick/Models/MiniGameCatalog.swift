import SwiftUI
import UIKit

/// 10 款 3A 质感互动照片决策游戏目录（淘汰操作均安全进入“待删清单”，零自动盲删）
enum MiniGameKind: String, CaseIterable, Identifiable, Sendable {
    case coinToss
    case luckyWheel
    case threeSecGut
    case tournament8
    case scratchBlindBox
    case islandSuitcase
    case bubblePop
    case flashMemory
    case tugOfWar
    case spaceTarget50MB

    var id: String { rawValue }

    var badgeNumber: Int {
        (Self.allCases.firstIndex(of: self) ?? 0) + 1
    }

    var title: String {
        switch self {
        case .coinToss: return "抛硬币定去留"
        case .luckyWheel: return "幸运大转盘"
        case .threeSecGut: return "3 秒直觉快选"
        case .tournament8: return "照片八强淘汰赛"
        case .scratchBlindBox: return "盲盒刮刮卡"
        case .islandSuitcase: return "孤岛行李箱"
        case .bubblePop: return "解压戳泡泡"
        case .flashMemory: return "1 秒闪现记忆"
        case .tugOfWar: return "去留拔河赛"
        case .spaceTarget50MB: return "凑够 50MB 挑战"
        }
    }

    var subtitle: String {
        switch self {
        case .coinToss: return "24K 浮雕金币抛物线升空，落下瞬间照见真实心意"
        case .luckyWheel: return "精密棘轮物理阻尼转盘，拨片咔哒撞针听天意"
        case .threeSecGut: return "霓虹激光环绕倒计时，连击爆发测试第一直觉"
        case .tournament8: return "八强晋级树巅峰对决，加冕全场最佳冠军照片"
        case .scratchBlindBox: return "指尖自由刮开全息金属涂层，银屑飞溅唤醒回忆"
        case .islandSuitcase: return "拉丝铝旅行箱仅 3 个拍立得卡槽，治好选择困难"
        case .bubblePop: return "虹彩光学悬浮肥皂泡，一戳水花飞溅超爽解压"
        case .flashMemory: return "徕卡取景器双幕帘机械快门，闪光 1 秒测记忆深度"
        case .tugOfWar: return "双极等离子能量绳实时回弹对抗，蓄力冲线裁决"
        case .spaceTarget50MB: return "液态聚变能量舱动态吸收大文件，满载触发礼花"
        }
    }

    var tagText: String {
        switch self {
        case .coinToss: return "拟真物理"
        case .luckyWheel: return "棘轮阻尼"
        case .threeSecGut: return "极限连击"
        case .tournament8: return "巅峰晋级"
        case .scratchBlindBox: return "自由手刮"
        case .islandSuitcase: return "高定铝箱"
        case .bubblePop: return "虹彩流体"
        case .flashMemory: return "机械快门"
        case .tugOfWar: return "张力对抗"
        case .spaceTarget50MB: return "聚变瘦身"
        }
    }

    var iconName: String {
        switch self {
        case .coinToss: return "centsign.circle.fill"
        case .luckyWheel: return "dial.medium.fill"
        case .threeSecGut: return "bolt.badge.clock.fill"
        case .tournament8: return "trophy.fill"
        case .scratchBlindBox: return "wand.and.stars"
        case .islandSuitcase: return "suitcase.rolling.fill"
        case .bubblePop: return "bubbles.and.sparkles.fill"
        case .flashMemory: return "camera.aperture"
        case .tugOfWar: return "bolt.horizontal.circle.fill"
        case .spaceTarget50MB: return "flame.circle.fill"
        }
    }

    var tintColor: Color {
        switch self {
        case .coinToss: return Color(red: 0.96, green: 0.66, blue: 0.12)
        case .luckyWheel: return Color(red: 0.95, green: 0.26, blue: 0.52)
        case .threeSecGut: return Color(red: 0.98, green: 0.28, blue: 0.24)
        case .tournament8: return Color(red: 0.14, green: 0.52, blue: 0.98)
        case .scratchBlindBox: return Color(red: 0.58, green: 0.32, blue: 0.96)
        case .islandSuitcase: return Color(red: 0.10, green: 0.68, blue: 0.72)
        case .bubblePop: return Color(red: 0.12, green: 0.72, blue: 0.96)
        case .flashMemory: return Color(red: 0.36, green: 0.40, blue: 0.95)
        case .tugOfWar: return Color(red: 0.16, green: 0.76, blue: 0.46)
        case .spaceTarget50MB: return Color(red: 0.06, green: 0.78, blue: 0.66)
        }
    }

    var secondaryTintColor: Color {
        switch self {
        case .coinToss: return Color(red: 0.82, green: 0.42, blue: 0.04)
        case .luckyWheel: return Color(red: 0.58, green: 0.20, blue: 0.92)
        case .threeSecGut: return Color(red: 1.00, green: 0.58, blue: 0.10)
        case .tournament8: return Color(red: 0.38, green: 0.24, blue: 0.92)
        case .scratchBlindBox: return Color(red: 0.90, green: 0.30, blue: 0.72)
        case .islandSuitcase: return Color(red: 0.12, green: 0.44, blue: 0.86)
        case .bubblePop: return Color(red: 0.56, green: 0.36, blue: 0.98)
        case .flashMemory: return Color(red: 0.12, green: 0.64, blue: 0.94)
        case .tugOfWar: return Color(red: 0.96, green: 0.32, blue: 0.26)
        case .spaceTarget50MB: return Color(red: 0.10, green: 0.52, blue: 0.98)
        }
    }

    var heroGradient: LinearGradient {
        LinearGradient(
            colors: [tintColor, secondaryTintColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
