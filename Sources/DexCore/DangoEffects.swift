import Foundation

/// Sunbreak kitchen skill IDs are the original Dex IDs (dump index + 1).
/// Reference text; calculator selections are resolved explicitly by DamageSkillEngine.
public struct DangoEffect: Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let metrics: [DangoMetric]
    public let notes: [String]
    public let caveats: [String]
    public let sources: [DangoSource]

    fileprivate init(_ id: Int, _ name: String, _ metrics: [DangoMetric], notes: [String] = [], caveats: [String] = [], sources: [DangoSource] = []) {
        self.id = id; self.name = name; self.metrics = metrics
        self.notes = notes; self.caveats = caveats
        self.sources = [.reference] + sources.filter { $0 != .reference }
    }
}

public struct DangoMetric: Sendable {
    public let label: String
    public let values: [String]

    fileprivate init(_ label: String, _ level1: String, _ level2: String, _ level3: String, _ level4: String) {
        self.label = label; values = [level1, level2, level3, level4]
    }
    fileprivate init(_ label: String, repeating value: String) {
        self.label = label; values = Array(repeating: value, count: 4)
    }
}

public enum DangoSource: String, CaseIterable, Sendable {
    case reference, kuroyonhon, bonjin, ato, pyroTest, riderTest, weakenerTest

    public var title: String {
        switch self {
        case .reference: return "曙光解包参考表 · 团子"
        case .kuroyonhon: return "kuroyonhon · 食事技能"
        case .bonjin: return "凡人猎人数据库 · 团子技能"
        case .ato: return "A-to · 团子等级效果"
        case .pyroTest: return "A-to · 火药术与打磨术实测"
        case .riderTest: return "Game8 · 御龙时间实测"
        case .weakenerTest: return "A-to · 弱小招来实测"
        }
    }
    public var url: URL {
        let link: String
        switch self {
        case .reference: link = "https://docs.qq.com/sheet/DRnVXcXREV2hXRmZx?tab=hmvihu"
        case .kuroyonhon: link = "https://kuroyonhon.com/mhrisesb/program/sskill.php"
        case .bonjin: link = "https://bonjin-hunter-db.com/dangoskill-list/"
        case .ato: link = "https://a-to-monhan.com/2022/07/20/sunbure-syokuji-itiran/"
        case .pyroTest: link = "https://a-to-monhan.com/2022/08/03/syokuji-kayaku-kenma/"
        case .riderTest: link = "https://game8.jp/mhrise/466871"
        case .weakenerTest: link = "https://a-to-monhan.com/2022/07/15/syokuji-yowainokoi-matome/"
        }
        return URL(string: link)!
    }
}

public enum DangoEffects {
    public static let levelGuide = "普通竹签为 Lv.2；跃动竹签从上到下为 Lv.4、Lv.3、Lv.1。以下数值均以技能已发动为前提，表内概率是效果触发概率，并非用餐时的技能发动率。"

    public static func effect(for reference: EntryRef, game: Game) -> DangoEffect? {
        guard game == .sunbreak, reference.category == .dango else { return nil }
        return byID[reference.id]
    }

    public static let all: [DangoEffect] = {
        var effects: [DangoEffect] = [
            .init(1, "团子打磨术", [
                .init("打磨 1 次的概率", "1/9", "1/8", "1/7", "1/6"),
                .init("打磨 2 次的概率", "2/9", "2/8", "2/7", "2/6"),
                .init("打磨 3 次的概率", "6/9", "5/8", "4/7", "3/6")
            ], notes: ["未使用其他磨刀技能时，普通磨刀需 4 次动作；本技能将其缩短为 1–3 次。"], sources: [.pyroTest]),
            .init(2, "团子骑乘好手", [.init("御龙受击时\n计时扣减量", "×0.7", "×0.6", "×0.5", "×0.4")],
                  notes: ["减少御龙期间受到攻击所损失的时间；不延长未受击时自然流逝的御龙时限。"], sources: [.riderTest, .bonjin]),
            .init(3, "团子火场怪力", [
                .init("发动体力", repeating: "≤10"),
                .init("攻击力", "×1.3", "×1.35", "×1.35", "×1.35"),
                .init("防御力", "+0", "+0", "+50", "+100")
            ], notes: ["与装备技能“火场怪力”同时满足条件时，攻击倍率取团子效果，不将两者相乘。"], sources: [.kuroyonhon]),
            .init(4, "团子解体术【小】", [
                .init("剥取次数增加", repeating: "+1 次"),
                .init("综合触发概率", "15%", "20%", "25%", "30%"),
                .init("低概率分支权重", "90%", "80%", "70%", "60%"),
                .init("高概率分支权重", "10%", "20%", "30%", "40%")
            ], notes: ["两阶段抽选：低概率分支有 10% 概率增加 1 次，高概率分支为 60%。综合概率由两分支加权得到，例如 Lv.1 为 90%×10%＋10%×60%＝15%。参考表的 90／80／70／60 是分支权重，不是直接增加剥取的概率。"], sources: [.bonjin]),
            .init(5, "团子解体术【大】", [
                .init("剥取次数增加", repeating: "+1 次"),
                .init("综合触发概率", "26%", "32%", "38%", "44%"),
                .init("低概率分支权重", "90%", "80%", "70%", "60%"),
                .init("高概率分支权重", "10%", "20%", "30%", "40%")
            ], notes: ["两阶段抽选：低概率分支有 20% 概率增加 1 次，高概率分支为 80%。综合概率由两分支加权得到，例如 Lv.1 为 90%×20%＋10%×80%＝26%。"], sources: [.bonjin]),
            .init(6, "团子医疗术【小】", [.init("体力回复量", "×1.05", "×1.1", "×1.15", "×1.2")]),
            .init(7, "团子医疗术【大】", [.init("体力回复量", "×1.15", "×1.2", "×1.25", "×1.3")]),
            .init(8, "团子体术", [.init("固定耐力消耗", "×0.9", "×0.8", "×0.7", "×0.6")],
                  notes: ["作用于回避等固定量耐力消耗；不是持续冲刺等所有耐力消耗的统一倍率。"]),
            .init(9, "团子火药术", [
                .init("大桶爆弹", "威力×1.3", "升级为\n大桶爆弹G", "升级为\n大桶爆弹G", "升级为\n大桶爆弹G"),
                .init("大桶爆弹G／\n支给用大桶爆弹", "×1", "×1", "×1.5", "×2")
            ], notes: ["普通大桶升级后只获得原始大桶爆弹 G 的威力；Lv.3／4 的额外倍率只适用于原本就是 G 或支给用的爆弹。"],
                  caveats: ["参考表中 Lv.3／4 原始参数为 1.3／1.5，不能直接当作最终爆炸伤害倍率；上表采用实测及 kuroyonhon 的 ×1.5／×2。"], sources: [.pyroTest, .kuroyonhon]),
            .init(10, "团子特殊攻击术", [
                .init("异常状态积蓄", "+2", "+3", "+4", "+5"),
                .init("捕获麻醉积蓄", repeating: "×1.05＋1")
            ], notes: ["异常状态指毒、麻痹、睡眠、爆破积蓄，不包括眩晕。捕获麻醉积蓄补正不等于改变怪物的可捕获体力线。"], sources: [.kuroyonhon]),
            .init(11, "团子防御术【小】", [
                .init("每次受击触发率", repeating: "12.5%"),
                .init("触发时受到伤害", "×0.8", "×0.7", "×0.6", "×0.5")
            ], sources: [.bonjin]),
            .init(12, "团子防御术【大】", [
                .init("每次受击触发率", repeating: "25%"),
                .init("触发时受到伤害", "×0.8", "×0.7", "×0.6", "×0.5")
            ], sources: [.bonjin]),
            .init(13, "团子收获祭", [
                .init("采集点再生时间", "×0.9", "×0.8", "×0.7", "×0.6"),
                .init("原为 240 秒时", "216 秒", "192 秒", "168 秒", "144 秒")
            ], sources: [.kuroyonhon]),
            .init(14, "团子射击术", [
                .init("伤害强化触发率", "20%", "20%", "60%", "40%"),
                .init("触发时物理伤害", "×1.05", "×1.1", "×1.05", "×1.1"),
                .init("平均伤害倍率", "×1.01", "×1.02", "×1.03", "×1.04")
            ], notes: ["作用于弩弹／箭矢适用的物理伤害；不将倍率直接乘到属性伤害或炮击等独立伤害。平均倍率按触发概率加权，例如 Lv.3 为 60%×1.05＋40%×1＝1.03。"], sources: [.kuroyonhon]),
            .init(15, "团子幸运术", [
                .init("任务报酬栏增加", "50%：+1 格\n50%：+0 格", "+1 格", "50%：+1 格\n50%：+2 格", "+2 格")
            ], notes: ["增加任务报酬栏数量，受报酬栏上限限制；不是提高每个素材的掉率。"], sources: [.bonjin]),
            .init(16, "团子激运术", [
                .init("任务报酬栏增加", "50%：+2 格\n50%：+0 格", "+2 格", "50%：+2 格\n50%：+3 格", "+3 格")
            ], notes: ["增加任务报酬栏数量，受报酬栏上限限制；不是提高每个素材的掉率。"], sources: [.bonjin]),
            .init(17, "团子弹武好手", [.init("弹刀时斩味消耗", "50%：1\n50%：2", "1", "50%：0\n50%：1", "0")],
                  notes: ["未发动时一次弹刀通常消耗 2 点斩味。此技能减少弹刀消耗，本身不防止弹刀。"], sources: [.bonjin]),
            .init(18, "团子弱小招来！", [
                .init("普通单目标任务\n可出现的体力档", "最低 3 档", "最低 3 档", "最低 3 档", "最低 2 档"),
                .init("固定体力倍率", repeating: "无统一倍率")
            ], notes: ["上表是原有 5 档体力的普通单目标任务实测范围；技能改变体力档位的抽选，而不是将所有怪物体力乘以同一个数。需任务发布者在出发前发动，途中加入或怪物生成后进餐不能重抽已有体力。"],
                  caveats: ["Lv.1–3 各体力档的精确概率未确认，不把相同档位范围当作相同概率。多目标、固定体力、怪异讨究等任务需按各自任务表判断，不能套用上面的 5 档模型。"], sources: [.weakenerTest]),
            .init(19, "团子换算术", [.init("结算神火点数", "×1.1", "×1.2", "×1.3", "×1.4")], sources: [.bonjin]),
            .init(20, "团子粗暴射击", [
                .init("弩弹物理伤害", "×1.05", "×1.05", "×1.075", "×1.075"),
                .init("偏移恶化", "+2 档", "+1 档", "+2 档", "+1 档")
            ], notes: ["仅弩枪适用；不提高弓箭伤害，也不直接提高属性部分或独立爆炸伤害。"], sources: [.kuroyonhon]),
            .init(21, "团子轻功达人", [.init("奔墙耐力消耗", "×0.85", "×0.75", "×0.65", "×0.55")]),
            .init(22, "团子击晕术", [.init("眩晕积蓄", "×1.05", "×1.1", "×1.15", "×1.2")],
                  notes: ["只放大原本具有眩晕值的攻击，不给普通斩击新增眩晕值。"]),
            .init(23, "团子财运术", [
                .init("报酬金抽选①", "50%：×1.1", "50%：×1.2", "50%：×1.3", "55%：×1.4"),
                .init("报酬金抽选②", "30%：×1.15", "30%：×1.3", "30%：×1.45", "35%：×1.6"),
                .init("报酬金抽选③", "20%：×1.25", "20%：×1.5", "20%：×1.75", "10%：×3")
            ], notes: ["结算时从三个结果中抽取一个，倍率不相乘。"], sources: [.bonjin]),
            .init(24, "团子炮击术", [
                .init("铳枪炮击", "×1.05", "×1.1", "90%：×1.1\n10%：×1.15", "80%：×1.1\n20%：×1.15"),
                .init("彻甲榴弹爆炸", "×1.1", "×1.1", "通常 ×1.15\n强化 ×1.2 ※", "80%：×1.15\n20%：×1.25"),
                .init("龙击弹爆炸", "×1.1", "×1.15", "通常 ×1.15\n强化 ×1.2 ※", "80%：×1.15\n20%：×1.25"),
                .init("盾斧榴弹瓶", "×1.1", "×1.15", "80%：×1.15\n20%：×1.2", "80%：×1.15\n20%：×1.25"),
                .init("炮击不消耗斩味", "0%", "0%", "0%", "10%"),
                .init("彻甲／龙击弹\n不消耗弹药", "0%", "0%", "0%", "10%")
            ], notes: ["按攻击种类使用对应一行，通常与强化倍率是互斥抽选，不再相乘。盾斧强属性瓶不适用；弩弹爆炸中的属性部分不直接使用此倍率。"],
                  caveats: ["※ Lv.3 彻甲榴弹／龙击弹强化的触发率存在资料分歧：腾讯参考表记 20%，kuroyonhon 记 10%；暂不提供这两项的唯一平均倍率。", "参考表另有标为“龙杭？”的参数，具体适用动作未确认；不将其套到所有杭类动作上。"], sources: [.kuroyonhon]),
            .init(25, "团子大毅力", [
                .init("受击前体力", repeating: "≥64"),
                .init("致死伤害存活率", "50%", "100%", "100%", "100%"),
                .init("存活后额外回复", "+0", "+0", "+20", "+40"),
                .init("可生效次数", repeating: "1 次")
            ], notes: ["满足体力条件的致死一击保留 1 点体力，再应用额外回复；持续伤害等后续伤害仍可能导致力尽。"], sources: [.bonjin]),
            .init(26, "团子免疫术", [
                .init("防御力降低时长", repeating: "×0.5"),
                .init("回避削减属性\n异常时间的量", "×1.5", "×2", "1 次回避\n解除", "1 次回避\n解除"),
                .init("解除时体力回复", "+0", "+0", "+0", "+25\n仅 1 次")
            ], notes: ["属性异常指火、水、雷、冰、龙属性异常；回避削减时间的倍率不是异常总时长的倍率。"], sources: [.bonjin]),
            .init(27, "团子随从指导术", [.init("随从获得经验值", "×1.4", "×1.5", "×1.7", "×2")]),
            .init(28, "团子短期催眠术", [
                .init("攻击力", "+6", "+9", "+12", "+15"),
                .init("防御力", "+10", "+15", "+20", "+30"),
                .init("持续时间", "10 分钟", "10 分钟", "8 分钟", "8 分钟")
            ], notes: ["任务中仅生效 1 次；Lv.3／4 的加成更高，但持续时间缩短。"], sources: [.kuroyonhon]),
            .init(29, "团子坚定不移术", [
                .init("小硬直", repeating: "无效"),
                .init("坐倒反应", "不变", "减为小硬直", "减为小硬直", "减为小硬直"),
                .init("小硬直／坐倒\n类攻击伤害", "×1", "×1", "×0.8", "×0.7")
            ], notes: ["减伤只针对引发小硬直或坐倒的攻击，不是所有攻击均减伤。"], sources: [.bonjin]),
            .init(30, "团子健身术", [
                .init("决胜姿势 2\n需保持时间", "5 秒", "5 秒", "4 秒", "2 秒"),
                .init("攻击力", "+10", "+15", "+15", "+15"),
                .init("加成持续时间", repeating: "30 秒")
            ], notes: ["与怪力种子、焰蝶共用一个攻击增益组，不叠加；计算器可选择当前生效的一项。"],
                  caveats: ["姿势所需时间按腾讯参考表；kuroyonhon 的 Lv.1–4 记为 6／4／5／0 秒，与此表不同。攻击加算值和 30 秒持续时间一致。"], sources: [.bonjin, .kuroyonhon]),
            .init(31, "团子报酬金保险", [
                .init("首次力尽\n不计入任务的概率", "50%", "100%", "100%", "100%"),
                .init("力尽者防御增加", "+0", "+0", "+100", "+200"),
                .init("任务内次数", repeating: "全队 1 次")
            ], notes: ["对全队首次符合条件的力尽生效，不是每人都增加一次力尽机会。"], sources: [.bonjin]),
            .init(32, "团子复活术", [
                .init("同区域猎人／\n随从体力回复", "+50", "+100", "+150", "+150"),
                .init("同时解除异常", "无", "无", "无", "有"),
                .init("任务内次数", repeating: "1 次")
            ], notes: ["自己力尽时为同区域的队友与随从回复体力，不是让自己免于力尽。"], sources: [.bonjin]),
            .init(33, "团子环境生物召唤", [
                .init("石守蜥蜴增加", "+1 只", "+2 只", "+2 只", "+3 只"),
                .init("岩守蜥蜴增加", "+1 只", "+1 只", "+2 只", "+2 只"),
                .init("鳞守蜥蜴增加", "+0 只", "+1 只", "+1 只", "+1 只")
            ], notes: ["对应日文种类为イシモリトカゲ、イワオモリトカゲ、ウロコモリトカゲ；不是让所有环境生物的数量统一增加。"], sources: [.bonjin]),
            .init(34, "团子投掷术", [
                .init("投掷苦无伤害", "×1.4", "×1.5", "×1.6", "×1.7"),
                .init("异常苦无积蓄", "×1", "×1", "×1.2", "×1.2"),
                .init("投掷小桶爆弹\n命中伤害", "×1", "×1", "×1", "×3")
            ], caveats: ["上表采用腾讯参考表。kuroyonhon 的说明将 Lv.3 苦无写为 ×1.7，其实测记录支持 ×1.6。Lv.4 小桶伤害存在分歧：参考表／凡人数据库记 ×3，kuroyonhon 实测未见变化。计算器的小桶爆炸暂按不变处理，不虚构额外接触命中。"], sources: [.kuroyonhon, .bonjin])
        ]
        effects += remaining
        for (offset, element) in ["火", "水", "雷", "冰", "龙"].enumerated() {
            effects.append(.init(35 + offset * 2, "团子\(element)耐性【小】", [.init("\(element)属性耐性", "+3", "+5", "+7", "+10")]))
            effects.append(.init(36 + offset * 2, "团子\(element)耐性【大】", [.init("\(element)属性耐性", "+8", "+10", "+15", "+20")]))
        }
        return effects.sorted { $0.id < $1.id }
    }()

    private static let remaining: [DangoEffect] = [
        .init(45, "团子采蜜术", [
            .init("保证增加蜂蜜", "+0", "+1", "+1", "+2"),
            .init("额外抽选", "50%：再 +1", "无", "50%：再 +2", "50%：再 +4")
        ], notes: ["增加量以单次采集的原本数量为基准，额外抽选成功时再加上第二行数量。"], sources: [.ato]),
        .init(46, "团子饱腹术", [
            .init("耐力消耗", "×0.8", "×0.75", "×0.7", "×0.7"),
            .init("减耗持续时间", "60 秒", "90 秒", "120 秒", "120 秒"),
            .init("耐力上限\n随时间降低", "照常", "照常", "照常", "阻止")
        ]),
        .init(47, "团子引鸟术", [
            .init("鬼火鸟吸引范围", "×2.5", "×5", "×5", "×5"),
            .init("获得双份效果\n的概率", "0%", "0%", "50%", "100%")
        ], notes: ["双份效果相当于同次多获得 1 只鬼火鸟的加成，仍受花链能力上限限制。"]),
        .init(48, "团子悬空术", [
            .init("翔虫悬停时长", "+2 秒", "+4 秒", "+4 秒", "+4 秒"),
            .init("悬停时红血\n自动回复速度", "×1", "×1", "×3", "×4"),
            .init("悬停时体力回复", "无", "无", "无", "约每 0.3333\n秒 +1")
        ], notes: ["回复加成仅在翔虫悬停期间生效，不是普通跳跃滞空或全程持续回复。"]),
        .init(49, "团子防护术", [
            .init("累计受伤阈值", "200", "200", "200", "150"),
            .init("下次受到伤害", "×0.8", "×0.7", "×0.6", "×0.5")
        ], notes: ["累计受到指定伤害后，减轻下一次伤害；与按概率发动的“团子防御术【小／大】”不同。"]),
        .init(50, "团子强化延长术", [.init("效果持续时间", "×1.25", "×1.5", "×1.75", "×2")],
              notes: ["仅作用于部分瞬间强化环境生物；不是所有装备技能、武器强化或道具的持续时间倍率。"]),
        .init(51, "团子生命力", [.init("受伤转为\n红色槽的比例", "60%", "75% ※", "85%", "100%")],
              notes: ["增加可自然回复的红血部分，不直接减免这次受到的伤害。"],
              caveats: ["※ Lv.2 按腾讯参考表为 75%；凡人猎人数据库等旧资料记为 70%，此项仍需游戏实测核对。"], sources: [.bonjin]),
        .init(52, "团子逃跑术", [
            .init("逃离大型怪物时\n耐力消耗", "×0.85", "×0.7", "×0.5", "×0.5"),
            .init("飞扑躲过攻击\n后攻击力", "+0", "+0", "+0", "+20"),
            .init("攻击加成时间", "无", "无", "无", "30 秒")
        ], notes: ["Lv.4 的攻击加成需在跳跃回避（飞扑）期间躲过怪物攻击，不是每次普通翻滚都会发动。"], sources: [.bonjin]),
        .init(53, "团子腿甲术", [
            .init("受到伤害", "×0.9", "×0.8", "×0.7", "×0.5"),
            .init("小硬直", "照常", "照常", "照常", "无效")
        ], notes: ["仅在纳刀状态冲刺和疾翔期间生效。"], sources: [.bonjin]),
        .init(54, "团子迅速切换术", [
            .init("迅速切换回复体力", "+10", "+15", "+20", "+30"),
            .init("切换后冲锋\n耐力消耗", "照常", "照常", "照常", "0")
        ], notes: ["“冲锋”指迅速切换后的回避动作，不是所有冲刺。"]),
        .init(55, "团子牵绊术", [
            .init("猎人防御力", "+5", "+10", "+10", "+15"),
            .init("随从防御力", "+5", "+10", "+10", "+15"),
            .init("艾露猫异常积蓄", "+0", "+0", "+5", "+10"),
            .init("牙猎犬攻击力", "+0", "+0", "+10", "+10"),
            .init("持续时间", repeating: "300 秒")
        ], notes: ["与随从进行“击掌”或“握手”后生效。数值按腾讯解包参考表列出。"]),
        .init(56, "团子超回复力", [
            .init("体力回复速度", "每 3 秒 +1", "每 2 秒 +1", "每 1 秒 +1", "每 1 秒 +1"),
            .init("被大型怪物发现\n后仍然回复", "否", "否", "否", "是")
        ], sources: [.kuroyonhon, .ato])
    ]

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
}
