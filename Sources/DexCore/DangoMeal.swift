import Foundation

public struct DangoSelection: Codable, Equatable, Sendable {
    public var skillID = 0
    public var level = 2
    public var active = true
    public init(skillID: Int = 0, level: Int = 2, active: Bool = true) {
        self.skillID = skillID; self.level = level; self.active = active
    }
}

public struct DangoMeal: Codable, Equatable, Sendable {
    public var slots = Array(repeating: DangoSelection(), count: 3)
    /// 0: probability-weighted damage, 1: no proc, 2: proc.
    public var marksmanOutcome = 0
    /// Build-up and Might Seed occupy the same buff group; the user selects the current one.
    public var preferTrainer = false
    public init() {}

    public func validate() throws {
        let ids = slots.map(\.skillID).filter { $0 != 0 }
        guard slots.count == 3, Set(ids).count == ids.count,
              slots.allSatisfy({ (0...56).contains($0.skillID) && (1...4).contains($0.level) }),
              (0...2).contains(marksmanOutcome) else {
            throw DexError("请选择最多 3 种不同的团子技能，等级为 Lv.1–4。")
        }
    }
    public func level(_ id: Int) -> Int {
        slots.first { $0.skillID == id && $0.active }?.level ?? 0
    }
    public static func condition(_ id: Int) -> String? {
        switch id {
        case 3: return "体力 ≤10"
        case 28: return "用餐后的 10 分钟（Lv.1–2）／8 分钟（Lv.3–4）内"
        case 30: return "决胜姿势 2 触发后的 30 秒内"
        case 52: return "Lv.4 飞扑成功躲过攻击后的 30 秒内"
        default: return nil
        }
    }
    public static func calculationNote(_ id: Int) -> String {
        switch id {
        case 3: return "增加基础攻击倍率；覆盖装备火场怪力的攻击倍率。"
        case 14: return "仅适用弹／箭的物理部分；分别取整后按触发概率求期望。"
        case 20: return "仅适用轻弩／重弩的弹物理部分，不提高弓箭或属性伤害。"
        case 28: return "直接增加攻击面板；时间结束后关闭当前发动开关。"
        case 30: return "与怪力种子共用一个加攻组，不能相加。"
        case 52: return "仅 Lv.4 的飞扑后攻击增益影响本页伤害。"
        case 9: return "选择道具组的爆弹动作时自动计算升级与威力加成，并联动炸弹客。"
        case 24: return "自动识别炮击、榴弹瓶、彻甲／龙击弹，按对应倍率与触发概率计算。"
        case 34: return "选择投掷苦无时自动计算；不放大爆弹的范围爆炸。"
        case 10, 22: return "自动计入适用的异常／眩晕积蓄；积蓄与直接伤害分开显示。"
        case 35...44: return "对应属性耐性自动参与龙气转换；不会直接给武器属性乘倍率。"
        default: return "效果已保留；不直接改变本页单次动作的物理或属性伤害。"
        }
    }
}
