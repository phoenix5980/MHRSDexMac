import Foundation

/// English catalog names are stable across the app's display languages. Only verified
/// rules are offered; unknown imported skills stay visible in the UI, never discarded.
public struct DamageSkillDefinition: Identifiable, Sendable {
    public var id: String
    public var name: String
    public var maxLevel: Int
    public var states: [String]
    public var note: String
    public var conditional: Bool { !states.isEmpty }
}

public struct DamageSkillSelection: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var level: Int
    /// 0 means inactive for conditional skills. Unconditional skills ignore this value.
    public var state: Int
    public init(id: String, name: String = "", level: Int, state: Int = 0) {
        self.id = id; self.name = name.isEmpty ? id : name; self.level = level; self.state = state
    }
}

public struct DamageSkillSetup: Codable, Sendable {
    public var selections: [DamageSkillSelection] = []
    public var hiddenElement = false
    public var hasStatus = false
    public var wounded = false
    /// Wilds WEX uses the ORIGINAL (unwounded) physical hitzone, per damage type.
    public var originalHitzones = [60.0, 60.0, 60.0]
    /// Sunbreak only: 0 normal, 1 archdemon, 2 demon, 3 feral demon.
    public var dualBladeMode = 0
    public var scroll = 0 // 0 red, 1 blue; shared by Mail of Hellfire and Dereliction
    /// Wilds only: 0 none, 1 infected, 2 recovered. Shared by Antivirus and Gore's set.
    public var frenzy = 0
    public var powercharm = false
    public var powertalon = false
    public var demondrug = 0 // 0 none, 1 regular, 2 mega; mutually exclusive
    public var mightSeed = false
    public var demonPowder = false
    public var manualCritical = false
    /// Optional so sessions saved before 0.3.8 decode without resetting any fields.
    public var dango: DangoMeal?
    public var sunbreak: SunbreakSetup?
    public init() {}
}

public struct DamageSkillResolution: Sendable {
    public var input: DamageInput
    public var notes: [String]
}

public enum DamageSkillEngine {
    public static func definitions(for game: Game) -> [DamageSkillDefinition] {
        let wilds = game == .wilds, world = game == .iceborne
        var result: [DamageSkillDefinition] = []
        func add(_ id: String, _ name: String, _ max: Int, _ states: [String] = [], _ note: String = "") {
            result.append(.init(id: id, name: name, maxLevel: max, states: states, note: note))
        }
        func active(_ id: String, _ name: String, _ max: Int, _ condition: String) {
            add(id, name, max, ["未发动", condition])
        }
        add("Attack Boost", "攻击", wilds ? 5 : 7)
        add("Critical Eye", "看破", wilds ? 5 : 7)
        add("Critical Boost", "超会心", wilds ? 5 : 3)
        add("Weakness Exploit", "弱点特效", wilds ? 5 : 3, [], wilds ? "按原始物理肉质 ≥45 判断；伤口奖励另行勾选。" : "按各击物理肉质 ≥45 自动判断。")
        for (id, name) in zip(["Fire", "Water", "Thunder", "Ice", "Dragon"], ["火", "水", "雷", "冰", "龙"]) {
            add(id + " Attack", name + "属性攻击强化", wilds ? 3 : world ? 6 : 5, [], "仅对武器的对应属性生效。")
        }
        add("Critical Element", "会心击【属性】", world ? 1 : 3)
        active("Agitator", "挑战者", world ? 7 : 5, "怪物愤怒中")
        active("Peak Performance", "无伤", wilds ? 5 : 3, "体力全满")
        active("Resentment", "怨恨", 5, "存在红色体力")
        active("Maximum Might", "精神抖擞", world ? 5 : 3, "耐力条件已满足")
        active("Latent Power", "力量解放", world ? 7 : 5, "效果发动中")
        active("Offensive Guard", "攻击守势", 3, "精准防御增益中")
        active("Heroics", "火场怪力", world ? 7 : 5, "体力 ≤35%")
        if !wilds { active("Affinity Sliding", "滑走强化", 1, "滑行增益中") }
        active("Coalescence", "转祸为福", 3, "解除异常后的增益中")
        if !wilds { add("Fortify", "不屈", 1, ["未发动", "力尽 1 次", "力尽 2 次"]) }
        if !world {
            active("Adrenaline Rush", "巧击", wilds ? 5 : 3, "回避触发增益中")
            active("Counterstrike", "因祸得福", 3, "被击飞后的增益中")
            active("Foray", "攻势", wilds ? 5 : 3, "目标处于对应异常中")
            add("Burst", "连击", wilds ? 5 : 3, ["未发动", "1–4 次命中", "已连续命中 5 次以上"], "按当前层数计算整套动作，不模拟中途叠层或过期。")
            add("Bludgeoner", "钝器能手", 3, [], "按当前斩味自动判断。")
        }
        if game == .sunbreak {
            active("Resuscitate", "死里逃生", 3, "异常状态中")
            add("Kushala Blessing", "钢壳的恩惠", 4, [], "1 / 2 级提高水、冰属性；3 / 4 级不再增伤。")
            add("Teostra Blessing", "炎鳞的恩惠", 4, [], "自动计入火属性与爆破积蓄增幅。")
            add("Stormsoul", "风雷合一", 5, [], "计算雷、龙属性；载入工作台时，4 / 5 级自动提升防具固有技能，装饰珠技能不提升。")
            active("Dragonheart", "龙气活性", 5, "低血量龙异常已发动")
            add("Mail of Hellfire", "业铠【修罗】", 3, ["未发动", "效果发动中"], "红书增加攻击，蓝书增加属性；共用下方疾替书状态。")
            add("Dereliction", "伏魔耗命", 3, ["未发动", "1 只啮生虫", "2 只啮生虫", "3 只啮生虫"], "红书增加属性，蓝书增加攻击；共用下方疾替书状态。")
            add("Bloodlust", "狂龙症【蚀】", 3, ["未发动", "感染中", "已克服"], "感染的攻击／属性与克服的会心不会同时计入。")
            add("Strife", "奋斗", 3, ["未发动", "红色体力不足 60%", "红色体力达到 60%"])
            add("Blood Awakening", "气血觉醒", 3, ["未发动", "第一阶段 · 回血 ≥50", "第二阶段 · 回血 ≥150"])
            add("Element Exploit", "弱点特效【属性】", 3, [], "属性肉质 ≥20 时自动发动；与百龙技能不是同一效果。")
            active("Grinder (S)", "打磨术【锐】", 3, "磨刀增益中")
            active("Sneak Attack", "偷袭", 3, "从怪物后方攻击")
            active("Buildup Boost", "积蓄时攻击强化", 3, "计入（按武器状态中的积蓄抽选）")
            active("Inspiration", "激励", 1, "激励增益中")
            active("Wall Runner", "墙面移动", 3, "奔墙后的攻击增益中")
            add("Frostcraft", "寒气炼成", 3, ["未积蓄", "第 1 段", "第 2 段", "第 3 段"], "按当前槽计算；阶段不超过技能等级。连续动作消耗寒气后，应分段计算。")
            active("Dragon Conversion", "龙气转换", 3, "转换生效（按当前疾替书）")
            active("Bladescale Hone", "刃鳞打磨", 3, "回避后的接击瓶强化中")
            active("Status Trigger", "状态异常必定累积", 3, "回避后的必定积蓄中")
            // Every catalog skill remains selectable. Direct and indirect damage
            // rules are resolved below or per hit; utility effects stay explicit.
            let existing = Set(result.map(\.id))
            for effect in SkillEffects.all where !existing.contains(effect.english) {
                result.append(.init(id: effect.english, name: effect.name, maxLevel: effect.levels.count, states: [],
                                    note: SunbreakCombat.skillRole(effect.english)))
            }
        }
        if world {
            add("Free Elem/Ammo Up", "属性解放／装填扩充", 3, [], "仅解放隐藏属性；装填量不改变单击伤害。")
            add("Non-elemental Boost", "无属性强化", 1, [], "仅近战无属性或未解放的隐藏属性武器；弩需额外核对可用弹种。")
            add("True Critical Element", "真·会心击【属性】", 1, [], "覆盖普通属性会心，不重复相乘。")
            active("Dragonvein Awakening", "龙脉觉醒", 1, "拔刀中")
            active("True Dragonvein Awakening", "真·龙脉觉醒", 1, "拔刀中")
            active("Element Acceleration", "属性加速", 1, "连续攻击增益中")
            active("True Element Acceleration", "真·属性加速", 1, "连续攻击增益中")
        }
        if wilds {
            active("Ambush", "急袭", 3, "隐身攻击增益中")
            add("Antivirus", "无我之境", 3, [], "克服狂龙症时增加会心；在下方选择统一狂龙状态。")
            add("Gore Magala's Tyranny", "黑蚀龙之力", 2, [], "黑蚀一体 II 的攻击增益按下方狂龙状态计算。")
            add("Ebony Odogaron's Power", "凶爪龙之力", 2, [], "连击发动时自动加入连击强化的攻击增幅。")
            add("Slicked Blade", "濡湿刀纹", 3, ["未发动", "水湿", "泡沫", "水湿＋泡沫"])
            add("Elemental Absorption", "属性吸收", 3, ["未发动", "吸收 1 次", "吸收 2 次", "吸收 3 次"])
            active("Doshaguma's Might", "辟兽之力", 2, "力量自豪增益中")
            active("Jin Dahaad's Revolt", "冻峰龙的叛逆", 2, "束缚反攻增益中")
            active("Blangonga's Spirit", "雪狮子王的斗志", 2, "战吼增益中")
        }
        return result
    }

    /// Import all equipment skills, including unmodelled ones, so omissions are reviewable.
    public static func imported(_ levels: [Int: Int], catalog: Catalog) -> [DamageSkillSelection] {
        let definitions = Dictionary(uniqueKeysWithValues: definitions(for: catalog.game).map { ($0.id, $0) })
        return catalog.all(.skills).compactMap { entry in
            guard let level = levels[entry.id], level > 0 else { return nil }
            let maxLevel = definitions[entry.english]?.maxLevel ?? max(1, entry.fields.int("MaxLv"))
            return DamageSkillSelection(id: entry.english, name: entry.name, level: min(level, maxLevel))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public static func resolve(_ base: DamageInput, game: Game, setup: DamageSkillSetup, damageType: Int = 0, motionHit: MotionHit? = nil) throws -> DamageSkillResolution {
        guard (1...14).contains(base.weaponType), (0...6).contains(base.sharpness), (0...5).contains(base.element),
              [base.attack, base.elementValue, base.affinity, base.physicalHitzone, base.elementHitzone].allSatisfy(\.isFinite),
              base.attack >= 0, base.elementValue >= 0, (-100...100).contains(base.affinity),
              setup.originalHitzones.count == 3, setup.originalHitzones.allSatisfy({ $0.isFinite && (0...100).contains($0) }),
              (0...2).contains(damageType) else { throw DexError("请检查武器基础面板与肉质；数值必须有效。") }
        let defs = Dictionary(uniqueKeysWithValues: definitions(for: game).map { ($0.id, $0) })
        // Merge duplicate identities defensively; importing/adding in the UI already prevents them.
        var selected: [String: DamageSkillSelection] = [:]
        for selection in setup.selections where selection.level > 0 {
            if selected[selection.id] == nil || selected[selection.id]!.level < selection.level { selected[selection.id] = selection }
        }
        func level(_ id: String) -> Int {
            guard let d = defs[id], let s = selected[id], !d.conditional || (s.state > 0 && s.state < d.states.count) else { return 0 }
            let storm = selected["Stormsoul"]?.level ?? 0
            let armor = setup.sunbreak?.armorSkillLevels?[id] ?? 0
            let extra = game == .sunbreak && id != "Stormsoul" && armor > 0 && storm >= 4 ? min(2,storm-3) : 0
            return min(d.maxLevel, max(0, s.level) + extra)
        }
        func state(_ id: String) -> Int { selected[id]?.state ?? 0 }
        func value(_ values: [Double], _ level: Int) -> Double { level > 0 ? values[min(level, values.count) - 1] : 0 }
        let world = game == .iceborne, wilds = game == .wilds, rise = game == .sunbreak
        let meal = rise ? setup.dango : nil
        try meal?.validate()
        let combat = setup.sunbreak ?? SunbreakSetup()
        if rise { try combat.validate() }
        let type = base.weaponType, melee = type < 12
        var baseRaw = base.attack / (base.displayedAttack ? DamageCalculator.displayFactor(game: game, weaponType: type) : 1)
        if rise && [12,13].contains(type) && combat.barrel {
            let barrel = type == 12 ? (level("Tune-Up") >= 2 ? 1.075 : 1.049) : (level("Tune-Up") >= 2 ? 1.149 : 1.125)
            let weapon = combat.baseWeaponAttack ?? baseRaw
            baseRaw += floor(weapon * barrel) - weapon
        }
        var baseElement = base.element == 0 ? 0 : base.elementValue
        var rawAdd = 0.0, rawMultiplier = 1.0, rawWeaponMultiplier = 1.0
        var elementAdd = 0.0, elementMultiplier = 1.0, physicalDamage = 1.0, elementalDamage = 1.0
        var affinity = base.affinity, crit = 1.25, critElement = 1.0
        var notes: [String] = []
        func rawMultiply(_ factor: Double) {
            // Rise's skill attack multipliers add their increments; weapon-state multipliers are separate.
            if rise { rawMultiplier += factor - 1 } else { rawMultiplier *= factor }
        }
        let awakening = level("True Dragonvein Awakening") > 0 ? 2 : level("Dragonvein Awakening") > 0 ? 1 : 0
        let acceleration = level("True Element Acceleration") > 0 ? 2 : level("Element Acceleration") > 0 ? 1 : 0
        let unlock = world ? min(3, level("Free Elem/Ammo Up") + (acceleration == 2 ? 3 : acceleration == 1 ? 2 : 0)) : 0
        if setup.hiddenElement {
            // Hidden elemental values are unlocked in display units, to the nearest ten.
            baseElement = (baseElement * Double(unlock) / 30).rounded() * 10
        }
        let canElement = base.element != 0 && baseElement > 0
        if setup.powercharm { rawAdd += 6 }
        if setup.powertalon && !wilds { rawAdd += 9 }
        rawAdd += setup.demondrug == 1 ? 5 : setup.demondrug == 2 ? 7 : 0
        let trainer = meal?.level(30) ?? 0
        if setup.mightSeed && !(trainer > 0 && meal?.preferTrainer == true) { rawAdd += 10 }
        if setup.demonPowder { rawAdd += 10 }
        if let meal {
            let booster = meal.level(28)
            rawAdd += value([6,9,12,15], booster)
            if booster > 0 { notes.append("团子短期催眠术 Lv.\(booster)：攻击 +\(Int(value([6,9,12,15], booster)))，按当前有效期计算。") }
            if trainer > 0 {
                if !setup.mightSeed || meal.preferTrainer {
                    rawAdd += value([10,15,15,15], trainer)
                    notes.append("团子健身术：攻击 +\(trainer == 1 ? 10 : 15)；同组怪力种子不重复叠加。")
                } else { notes.append("团子健身术未叠加：当前同组增益选用怪力种子 +10。") }
            }
            if meal.level(52) == 4 { rawAdd += 20; notes.append("团子逃跑术 Lv.4：飞扑增益中，攻击 +20。") }
            for slot in meal.slots where slot.skillID > 0 && slot.active && ![3,9,10,14,20,22,24,28,30,34,52].contains(slot.skillID) && !(35...44).contains(slot.skillID) {
                let name = DangoEffects.all.first { $0.id == slot.skillID }?.name ?? "团子"
                notes.append(name + "：" + DangoMeal.calculationNote(slot.skillID))
            }
        }
        if rise && type == 4 {
            if setup.dualBladeMode == 1 { elementMultiplier *= 1.2 }
            if setup.dualBladeMode == 2 { elementMultiplier *= 1.35 }
            if setup.dualBladeMode == 3 { rawWeaponMultiplier *= 1.2 }
        }
        if rise {
            if type == 1 && combat.powerSheathe { rawWeaponMultiplier *= 1.1 }
            if type == 2 { rawWeaponMultiplier *= [1,1.05,1.1,1.2][combat.longSwordGauge]; elementMultiplier *= [1,1.05,1.1,1.2][combat.longSwordGauge] }
            if type == 7 { rawWeaponMultiplier *= [1,1.05,1.1,1.15][combat.anchorRage] * (combat.spiralThrust ? 1.1 : 1) }
            if type == 8 && combat.eruptingCannon { rawWeaponMultiplier *= 1.3; elementMultiplier *= 1.3 }
            if type == 11 { rawWeaponMultiplier *= combat.extracts == 3 ? 1.2 : combat.extracts == 2 ? 1.1 : 1 }
            if type == 12 && combat.fanningManeuver { rawWeaponMultiplier *= 1.1 }
            if type == 14 && combat.herculeanDraw { rawWeaponMultiplier *= 1.1 }
            if combat.drawWindow || combat.drawAttack && motionHit?.tags?.contains("draw") == true { affinity += value([15,30,60],level("Critical Draw")) }
            if combat.affinityMelody { affinity += 20 }
        }
        let attack = level("Attack Boost")
        if rise {
            rawAdd += value([3,6,9,7,8,9,10], attack)
            if attack >= 4 { rawMultiply(value([1,1,1,1.05,1.06,1.08,1.1], attack)) }
        } else if world {
            rawAdd += Double(attack * 3); if attack >= 4 { affinity += 5 }
        } else {
            rawAdd += value([3,5,7,8,9], attack)
            if attack >= 4 { rawMultiply(value([1,1,1,1.02,1.04], attack)) }
        }
        affinity += value(wilds ? [4,8,12,16,20] : [5,10,15,20,25,30,40], level("Critical Eye"))
        let boost = level("Critical Boost")
        if boost > 0 { crit = value(wilds ? [1.28,1.31,1.34,1.37,1.4] : [1.3,1.35,1.4], boost) }
        let weak = level("Weakness Exploit")
        let weakHitzone = wilds && setup.wounded ? setup.originalHitzones[damageType] : base.physicalHitzone
        if weakHitzone >= 45 {
            affinity += value(rise ? [15,30,50] : world ? [10,15,30] : [5,10,15,20,30], weak)
            if setup.wounded && !rise { affinity += value(world ? [5,15,20] : [3,5,10,15,20], weak) }
        }
        affinity += value(world ? [10,20,30,40,40] : [10,20,30], level("Maximum Might"))
        affinity += value(world ? [10,20,30,40,50,50,60] : [10,20,30,40,50], level("Latent Power"))
        if level("Affinity Sliding") > 0 { affinity += 30 }
        let agitator = level("Agitator")
        rawAdd += Double(agitator * 4)
        affinity += value(world ? [5,5,7,7,10,15,20] : [3,5,7,10,15], agitator)
        rawAdd += value(wilds ? [3,6,10,15,20] : [5,10,20], level("Peak Performance"))
        rawAdd += Double(level("Resentment") * 5)
        rawAdd += value(wilds ? [10,15,20,25,30] : [10,15,30], level("Adrenaline Rush"))
        rawAdd += value([10,15,25], level("Counterstrike"))
        rawAdd += value([5,10,20], level("Resuscitate"))
        if level("Inspiration") > 0 { rawAdd += 10 }
        if rise && level("Wall Runner") == 3 { rawAdd += 20 }
        let guardLevel = level("Offensive Guard")
        if guardLevel > 0 { rawMultiply(1 + Double(guardLevel) * 0.05) }
        let heroics = level("Heroics")
        if let foodHeroics = meal?.level(3), foodHeroics > 0 {
            rawMultiply(foodHeroics == 1 ? 1.3 : 1.35)
            notes.append("团子火场怪力：攻击倍率 ×\(foodHeroics == 1 ? "1.3" : "1.35")，覆盖装备火场怪力；体力按 ≤10 计算。")
        } else if heroics > 0 { rawMultiply(value(world ? [1,1.05,1.05,1.1,1.15,1.25,1.4] : [1,1.05,1.05,1.1,1.3], heroics)) }
        if level("Fortify") > 0 { rawMultiply(state("Fortify") == 1 ? 1.1 : 1.2) }
        if level("Ambush") > 0 { rawMultiply(1 + Double(level("Ambush")) * 0.05) }
        let bludgeoner = level("Bludgeoner")
        if melee && bludgeoner > 0 && base.sharpness <= (bludgeoner == 3 ? 3 : 2) {
            // Bludgeoner is a weapon multiplier in Rise, not part of the additive skill multiplier group.
            rawWeaponMultiplier *= bludgeoner == 1 ? 1.05 : 1.1
        }
        let foray = level("Foray")
        rawAdd += value(wilds ? [6,8,10,12,15] : [10,10,15], foray)
        affinity += value(wilds ? [0,5,10,15,20] : [0,10,20], foray)
        let elementSkill = ["", "Fire Attack", "Water Attack", "Thunder Attack", "Ice Attack", "Dragon Attack"][base.element]
        let elemental = level(elementSkill)
        if elemental > 0 {
            elementAdd += value(rise ? [2,3,4,4,4] : world ? [30,60,100,100,100,100] : [40,50,60], elemental)
            elementMultiplier *= value(rise ? [1,1,1.05,1.1,1.2] : world ? [1,1,1,1.05,1.1,1.2] : [1,1.1,1.2], elemental)
        }
        let criticalElement = level("Critical Element")
        if criticalElement > 0 {
            if world { critElement = [1,5,6,13].contains(type) ? 1.5 : type == 12 ? 1.25 : 1.35 }
            else { critElement = 1 + Double(criticalElement) * (wilds && [1,5,6,13].contains(type) ? 0.07 : 0.05) }
        }
        if level("True Critical Element") > 0 { critElement = [1,5,6,13].contains(type) ? 1.7 : type == 12 ? 1.4 : 1.55 }
        let coal = level("Coalescence")
        if coal > 0 {
            if wilds { elementMultiplier *= 1 + Double(coal) * ([2,3,4,7,11,14].contains(type) ? 0.05 : 0.1) }
            else { rawAdd += value([12,15,18], coal); elementAdd += value(world ? [30,60,90] : [2,3,4], coal) }
        }
        let burst = level("Burst")
        if burst > 0 {
            if state("Burst") == 1 { rawAdd += 5; elementAdd += rise ? 5 : [4,14].contains(type) ? 30 : melee ? 50 : 0 }
            else if rise {
                rawAdd += value(melee ? [10,12,15] : [8,9,10], burst)
                elementAdd += value(type == 4 ? [6,8,12] : type == 14 ? [6,8,10] : melee ? [8,10,15] : [6,7,8], burst)
            } else {
                rawAdd += value([1,6].contains(type) ? [10,12,14,16,18] : melee ? [8,10,12,15,18] : [6,7,8,9,10], burst)
                elementAdd += value([1,6].contains(type) ? [80,100,120,160,200] : [4,14].contains(type) ? [40,60,80,100,120] : melee ? [60,80,100,120,140] : [0,0,0,0,0], burst)
            }
        }
        if rise {
            if level("Dragon Conversion") > 0 && setup.scroll == 0 {
                let converted = SunbreakCombat.convertedElement(setup: setup, weaponType: type)
                elementAdd += converted
                notes.append("龙气转换：防具基础耐性、耐性技能、激昂与团子合并并逐项限制在 0–50 后，属性 +\(converted)。")
            }
            if [2,4].contains(base.element), level("Kushala Blessing") > 0 { elementMultiplier *= level("Kushala Blessing") == 1 ? 1.05 : 1.1 }
            if base.element == 1, level("Teostra Blessing") > 0 { elementMultiplier *= level("Teostra Blessing") == 1 ? 1.05 : 1.1 }
            if [3,5].contains(base.element), level("Stormsoul") > 0 { elementMultiplier *= 1 + Double(min(level("Stormsoul"), 3)) * 0.05 }
            let heart = level("Dragonheart")
            if heart >= 4 { rawMultiply(heart == 4 ? 1.05 : 1.1) }
            let mail = level("Mail of Hellfire")
            if setup.scroll == 0 { rawAdd += value([15,25,35], mail) }
            if mail > 0 && setup.scroll == 1 { elementMultiplier *= value([1.05,1.1,1.2], mail) }
            let dereliction = level("Dereliction"), qurio = state("Dereliction")
            if dereliction > 0 {
                if setup.scroll == 0 { elementAdd += [[5.0,8,12],[7,12,15],[10,15,20]][dereliction - 1][qurio - 1] }
                else { rawAdd += Double(10 + dereliction * 5 + (qurio - 1) * 5) }
            }
            let bloodlust = level("Bloodlust")
            if state("Bloodlust") == 1 { rawAdd += value([10,15,20], bloodlust); elementAdd += value([5,7,10], bloodlust) }
            if bloodlust > 0 && state("Bloodlust") == 2 { affinity += bloodlust == 1 ? 20 : 25 }
            let strife = level("Strife")
            if strife > 0 {
                let high = state("Strife") == 2
                elementMultiplier *= 1 + Double(strife + (high ? 1 : 0)) * 0.05
                affinity += value(high ? [10,15,20] : [5,10,10], strife)
            }
            let blood = level("Blood Awakening")
            if blood > 0 {
                let high = state("Blood Awakening") == 2
                rawAdd += value(melee ? (high ? [10,20,40] : [5,5,15]) : (high ? [8,15,25] : [4,4,10]), blood)
                elementAdd += value(melee ? (high ? [10,20,30] : [5,5,15]) : (high ? [8,10,15] : [4,4,8]), blood)
            }
            if base.elementHitzone >= 20 && level("Element Exploit") > 0 { elementalDamage *= value([1.1,1.125,1.15], level("Element Exploit")) }
            if level("Grinder (S)") > 0 && melee { physicalDamage *= 1.1; elementalDamage *= 1.075 }
            if level("Sneak Attack") > 0 { physicalDamage *= value([1.05,1.1,1.2], level("Sneak Attack")) }
            if level("Buildup Boost") > 0 {
                if setup.hasStatus { physicalDamage *= value([1.1,1.15,1.2], level("Buildup Boost")) }
                else { notes.append("积蓄时攻击强化未计入：当前武器未标记异常积蓄。") }
            }
        }
        if world {
            if level("Non-elemental Boost") > 0 {
                if melee && !canElement && (!setup.hasStatus || (setup.hiddenElement && unlock == 0)) { rawMultiply(1.05) }
                if !melee { notes.append("无属性强化未计入：弩需确认无法装填任何属性弹；本页未推断弹种。") }
            }
            if awakening > 0 { affinity += awakening == 1 ? 20 : 40; elementAdd += awakening == 1 ? 80 : 150 }
            if acceleration > 0 { elementAdd += acceleration == 1 ? 60 : 150 }
        }
        if wilds {
            if setup.frenzy == 2 { affinity += value([15,18,21,25], level("Antivirus") + 1) }
            if level("Gore Magala's Tyranny") == 2 { rawAdd += setup.frenzy == 1 ? 10 : setup.frenzy == 2 ? 15 : 0 }
            if burst > 0 { rawAdd += value([8,18], level("Ebony Odogaron's Power")) }
            rawAdd += value([10,25], level("Doshaguma's Might"))
            rawAdd += value([25,50], level("Jin Dahaad's Revolt"))
            rawAdd += value([3,6], level("Blangonga's Spirit"))
            let slick = level("Slicked Blade")
            if slick > 0 { affinity += Double(slick) * value([3,7,10], state("Slicked Blade")) }
            let absorption = level("Elemental Absorption")
            if absorption > 0 {
                elementAdd += value([1,6].contains(type) ? [50,80,100] : [4,12,13,14].contains(type) ? [30,40,50] : [40,50,60], absorption)
                elementAdd += Double(state("Elemental Absorption") - 1) * 10
            }
        }
        var raw = baseRaw * rawWeaponMultiplier * rawMultiplier + rawAdd
        var element = canElement ? baseElement * elementMultiplier + elementAdd : 0
        if rise {
            raw *= [1,1.1,1.2][combat.attackMelody]
            if combat.drawAttack && motionHit?.tags?.contains("draw") == true { raw += value([3,5,7], level("Punishing Draw")) }
            raw = floor(raw + 0.1 + 1e-8)
            if motionHit?.formula != "elementAmmo" { element = floor(element + 0.1 + 1e-8) }
            if level("Dragonheart") > 0 && base.element != 5 { element = 0; notes.append("龙气活性发动：龙属性以外的属性已停用。") }
        } else if world {
            if raw > baseRaw * 2 { raw = baseRaw * 2; notes.append("攻击已达到冰原的基础攻击 ×2 上限。") }
            raw = raw.rounded()
            let threshold = awakening == 2 ? 90.0 : awakening == 1 ? 120 : 240
            let cap = baseElement <= threshold ? baseElement + 150 : baseElement * (awakening == 2 ? 2.55 : awakening == 1 ? 2.2 : 1.6)
            if element > cap { element = cap; notes.append("属性已达到冰原当前觉醒状态的属性上限。") }
        } else {
            let cap = max(baseElement + 400, baseElement * 2.3)
            if element > cap { element = cap; notes.append("属性已达到荒野 ver.1.04 起的属性上限。") }
        }
        var effective = base
        if let meal {
            let marksman = meal.level(14), temper = meal.level(20)
            let shot = type >= 12 && damageType == 2
            if marksman > 0 && shot {
                let chance = value([0.2,0.2,0.6,0.4], marksman)
                effective.physicalProcChance = meal.marksmanOutcome == 1 ? 0 : meal.marksmanOutcome == 2 ? 1 : chance
                effective.physicalProcMultiplier = value([1.05,1.1,1.05,1.1], marksman)
                notes.append("团子射击术 Lv.\(marksman)：\(Int(chance * 100))% 概率，触发时物理 ×\(effective.physicalProcMultiplier!)；" + ["按触发／不触发分别取整后求期望。", "本次按未触发计算。", "本次按已触发计算。"][meal.marksmanOutcome])
            } else if marksman > 0 { notes.append("团子射击术未计入：当前命中不是适用的弹／箭物理伤害。") }
            if temper > 0 && [12,13].contains(type) && shot {
                let factor = temper <= 2 ? 1.05 : 1.075
                physicalDamage *= factor
                notes.append("团子粗暴射击 Lv.\(temper)：弩弹物理 ×\(factor)。")
            } else if temper > 0 { notes.append("团子粗暴射击未计入：仅适用弩弹物理伤害。") }
        }
        effective.attack = raw; effective.displayedAttack = false; effective.elementValue = element
        effective.affinity = min(100, max(-100, affinity))
        effective.criticalMultiplier = setup.manualCritical ? base.criticalMultiplier : crit
        effective.criticalElementMultiplier = setup.manualCritical ? base.criticalElementMultiplier : critElement
        effective.physicalMultiplier *= physicalDamage; effective.elementMultiplier *= elementalDamage
        effective.roundElementBeforeHitzone = world
        if affinity > 100 { notes.append("会心率超过 100%，伤害期望按 100% 计算。") }
        return .init(input: effective, notes: notes)
    }
}
