import SwiftUI
import UIKit

/// 10 种帮助决定照片去留的趣味互动小游戏（所有淘汰操作均仅进入“待删清单”，100% 由用户掌控最终决定权）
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
        case .coinToss: return "硬币抛起那一刻，你心里其实已经有答案了"
        case .luckyWheel: return "转动转盘听天意，不满意随时可以反悔改主意"
        case .threeSecGut: return "倒计时 3 秒不许纠结，超时自动放进待定"
        case .tournament8: return "8 张照片两两对决晋级，选出最喜欢的冠军"
        case .scratchBlindBox: return "手指涂抹刮开一角，看你能不能认出当时回忆"
        case .islandSuitcase: return "6 张里只能打包带走 3 张，治好什么都舍不得"
        case .bubblePop: return "像捏泡泡纸一样点破不要的照片，剩下的全留"
        case .flashMemory: return "照片只亮 1 秒就模糊，转头就忘说明可以删啦"
        case .tugOfWar: return "左右连点展开拔河较量，看哪边更能说服你"
        case .spaceTarget50MB: return "优先挑大文件，像闯关一样凑满 50MB 空间"
        }
    }

    var tagText: String {
        switch self {
        case .coinToss: return "治纠结"
        case .luckyWheel: return "轻松玩"
        case .threeSecGut: return "练直觉"
        case .tournament8: return "二选一"
        case .scratchBlindBox: return "测回忆"
        case .islandSuitcase: return "断舍离"
        case .bubblePop: return "超解压"
        case .flashMemory: return "测印象"
        case .tugOfWar: return "拼手速"
        case .spaceTarget50MB: return "清空间"
        }
    }

    var iconName: String {
        switch self {
        case .coinToss: return "centsign.circle.fill"
        case .luckyWheel: return "dial.medium.fill"
        case .threeSecGut: return "timer"
        case .tournament8: return "trophy.fill"
        case .scratchBlindBox: return "hand.draw.fill"
        case .islandSuitcase: return "suitcase.rolling.fill"
        case .bubblePop: return "bubbles.and.sparkles.fill"
        case .flashMemory: return "bolt.eye.fill"
        case .tugOfWar: return "arrow.left.and.right.circle.fill"
        case .spaceTarget50MB: return "gauge.with.dots.needle.67percent"
        }
    }

    var tintColor: Color {
        switch self {
        case .coinToss: return Color(uiColor: .systemOrange)
        case .luckyWheel: return Color(uiColor: .systemPink)
        case .threeSecGut: return Color(uiColor: .systemRed)
        case .tournament8: return Color(uiColor: .systemBlue)
        case .scratchBlindBox: return Color(uiColor: .systemPurple)
        case .islandSuitcase: return Color(uiColor: .systemTeal)
        case .bubblePop: return Color(uiColor: .systemCyan)
        case .flashMemory: return Color(uiColor: .systemIndigo)
        case .tugOfWar: return Color(uiColor: .systemGreen)
        case .spaceTarget50MB: return Color(uiColor: .systemMint)
        }
    }
}
