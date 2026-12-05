import Foundation

/// Final Sunbreak (16.x). Each hit keeps its own rounding, hitzone, critical
/// eligibility and food proc branch. Formula facts: kuroyonhon /mhrisesb/memo/2...15.php
/// and /program/skill.php, /program/sskill.php, /d/dame.php.
public enum SunbreakCombat {
    private static let direct: Set<String> = ["Mind's Eye", "Critical Draw", "Punishing Draw", "Artillery", "Load Shells", "Horn Maestro", "Normal/Rapid Up", "Pierce Up", "Spread Up", "Special Ammo Boost", "Rapid Fire Up", "Rapid Morph", "Charge Master", "Tune-Up", "Bombardier", "Bow Charge Plus", "Powder Mantle", "Intrepid Heart", "Hellfire Cloak"]
    private static let indirect: Set<String> = ["Furious", "Defense Boost", "Fire Resistance", "Water Resistance", "Thunder Resistance", "Ice Resistance", "Dragon Resistance", "Poison Attack", "Paralysis Attack", "Sleep Attack", "Blast Attack", "Slugger", "Stamina Thief", "Status Trigger", "Chameleos Blessing", "Teostra Blessing"]
    public static func skillRole(_ id: String) -> String {
        if direct.contains(id) { return "按武器、动作和命中类型自动应用；专用伤害独立结算。" }
        if indirect.contains(id) { return "自动计入适用的耐性转换或积蓄；积蓄与直接伤害分开显示。" }
        return "不直接改变当前命中的伤害；影响生存、资源、持续时间或行动能力。具体等级效果如下。"
    }
    static func factor(_ level: Int, _ values: [Double]) -> Double { level > 0 ? values[min(level,values.count)-1] : 1 }

    public static func convertedElement(setup: DamageSkillSetup, weaponType: Int) -> Double {
        let lv = setup.sunbreakLevel("Dragon Conversion"), c = setup.sunbreak ?? SunbreakSetup()
        guard lv > 0, setup.scroll == 0, c.resistances.count == 5 else { return 0 }
        let heart = setup.sunbreakLevel("Dragonheart")
        let defense = setup.sunbreakLevel("Defense Boost")
        let furious = setup.sunbreakLevel("Furious")
        let common = [3.0,5,10][lv-1] + (c.conversionBlueBuff ? (lv == 1 ? 10 : 15) : 0)
            + (defense >= 6 ? 5 : defense >= 4 ? 3 : 0) + (furious > 0 ? [5.0,10,20][furious-1] : 0)
            + (c.resistanceMelody ? 10 : 0)
        let elements = ["Fire", "Water", "Thunder", "Ice", "Dragon"]
        var total = 0.0
        for i in 0..<5 {
            let resist = setup.sunbreakLevel(elements[i] + " Resistance")
            let small = setup.dango?.level(35 + i*2) ?? 0, large = setup.dango?.level(36 + i*2) ?? 0
            let food = max(small > 0 ? [3.0,5,7,10][small-1] : 0, large > 0 ? [8.0,10,15,20][large-1] : 0)
            let amount = heart > 0 ? (heart == 1 ? 30.0 : 50) : c.resistances[i] + common + (resist > 0 ? [6.0,12,20][resist-1] : 0) + food
            total += min(50,max(0,amount))
        }
        return total * (weaponType < 12 ? (lv == 3 ? 0.25 : 0.15) : (lv == 3 ? 0.08 : 0.04))
    }

    private static func made(_ mv: Double, _ element: Double = 0, formula: String? = nil, label: String? = nil, tags: [String] = []) -> MotionHit {
        var h = MotionHit(motionValue: mv, elementMultiplier: element, damageType: 0, physicalMultiplier: 1, canCrit: formula == nil)
        h.formula = formula; h.label = label; h.tags = tags; return h
    }

    static func expand(_ motion: WeaponMotion, setup: DamageSkillSetup) throws -> [MotionHit] {
        let c = setup.sunbreak ?? SunbreakSetup(), n = motion.name, w = motion.weaponType
        var hits = motion.hits
        if hits.contains(where: { $0.formula == "shellAction" }) {
            let row = SunbreakWeaponData.shells[c.shellingID-1], type = (c.shellingID-1)/8
            let ground = n.contains("地裂斬"), full = n.contains("フルバレットファイア")
            let shellCount = [6,2,4][type] + (setup.sunbreakLevel("Load Shells") == 2 || n.contains("+1") ? 1 : 0)
            let prefix = hits.filter { $0.formula != "shellAction" }
            func shell(_ col: Int, _ label: String, _ count: Int = 1) -> [MotionHit] {
                var h = made(row[col], 1, formula: "shell", label: label, tags: ["artillery"] + (ground ? ["groundSplitter"] : []))
                h.fixedElement = row[col+1]; h.elementType = 1
                return Array(repeating: h, count: count)
            }
            func stake(_ erupting: Bool, _ fbf: Bool) -> [MotionHit] {
                var list: [MotionHit] = []
                if !fbf { list.append(made(28,1,label:"刺入")) }
                if !erupting {
                    let values = fbf ? (type == 1 ? [row[15]] : [row[15]] + Array(repeating:row[16],count:4)) : Array(repeating:row[10],count:[13,1,15][type])
                    for mv in values {
                        var h = made(mv, formula:"stake", label:"龙杭连续命中",tags:ground ? ["groundSplitter"] : [])
                        if type == 1 { h.stun = 65 }
                        h.damageType = type == 1 ? 1 : 0; list.append(h)
                    }
                }
                list += shell(erupting ? 13 : 11, erupting ? "爆杭爆炸" : "龙杭爆炸")
                if type == 1 && !erupting { list[list.count-1].stun = 10 }
                return list
            }
            if full { hits = shell(2,"全弹发射",shellCount) + stake(n.contains("爆杭"),true) + shell(8,"龙击炮",type == 2 ? 4 : 3) }
            else if n.contains("竜杭") || n.contains("爆杭") { hits = stake(n.contains("爆杭"),false) }
            else if n.contains("竜撃砲") { hits = shell(8,"龙击炮",type == 2 ? 4 : 3) }
            else if n.contains("フルバースト") { hits = shell(2,"全弹发射",n.contains("単発") ? 1 : shellCount) }
            else if n.contains("溜め") { hits = shell(n.contains("溜め2") && type == 1 ? 6 : 4,"蓄力炮击") }
            else { hits = shell(0,"炮击") }
            hits = prefix + hits
        }
        if w == 10 {
            let saed = n.contains("超高出力"), aed = n.contains("高出力") && !saed, gp = n.contains("反撃GP")
            let noPhials = n.contains("ビンなし") || c.phialCount == 0
            if c.phialCount == 0 && saed && !n.contains("ビンなし") { hits.removeLast() }
            func phial(_ impact: Double, _ element: Double, _ fixed: Double, _ shield: Int, count: Int = 1, ko: Double = 0, stamina: Double = 0) -> [MotionHit] {
                var raw = impact, el = element, fixedRaw = fixed
                if c.shieldCharged {
                    if shield == 1 { raw *= 1.32; el *= 1.3; fixedRaw *= 1.1 }
                    if shield == 2 { raw *= 1.2; el *= 1.3 }
                }
                var h = made((c.phialType == 5 ? fixedRaw : raw)*100, c.phialType == 5 ? el : 0,
                             formula: c.phialType == 5 ? "elementPhial" : "impactPhial", label: c.phialType == 5 ? "强属性瓶爆炸" : "榴弹瓶爆炸")
                if c.phialType != 5 { h.tags = ["artillery"]; h.stun = ko; h.exhaust = stamina }
                return Array(repeating:h,count:count)
            }
            if hits.first?.formula == "phialAction" {
                if n.contains("エアダッシュ") { hits = noPhials ? [] : phial(0.4,12,0.2,2,ko:80,stamina:10) }
                else if n == "GP" { hits = c.shieldCharged ? phial(0.05,2,0.01,0,ko:20,stamina:10) : [] }
                else { hits = phial(0.05,2,0.01,0,ko:10,stamina:3) }
            } else {
                if c.shieldCharged && (n.hasPrefix("斧") || n.contains("空中") || n.contains("エアダッシュ")) {
                    for i in hits.indices { hits[i].physicalMultiplier *= 1.1 }
                }
                if !noPhials {
                    if saed { hits += phial(gp ? 0.27 : 0.22,gp ? 13.5 : 11.25,gp ? 0.1 : 0.08,0,count:c.phialCount,ko:40,stamina:10) }
                    else if aed { hits += phial(gp ? 0.09 : 0.07,gp ? 6.25 : 5,0.01,1,count:3,ko:35,stamina:7) }
                    else if n.contains("属性解放斬り") { hits += phial(0.04,2,0.01,1,count:n.contains("Ⅱ") ? 2 : 1,ko:30,stamina:5) }
                }
                if c.shieldCharged && n.contains("盾突き") { hits += phial(0.044,1.5,0.011,0,count:2,ko:10,stamina:2) }
                else if n.contains("高圧属性") { hits += phial(0.05,2,0.01,0,ko:30,stamina:5) }
                else if c.swordCharged && n.hasPrefix("剣") && !n.contains("変形") { hits += phial(0.04,1.5,0.01,0,count:hits.count,ko:10,stamina:2) }
            }
        }
        if w == 9 && c.switchAxeAmped && !n.contains("粉塵") {
            let swordHits = n == "属性解放突き" || n.contains("飛翔竜剣") ? 0 : hits.filter { $0.formula == nil }.count
            // The amped-state burst ignores affinity but uses cut hitzone and sharpness.
            var burst = made(10,1,label:"高出力追加瓶",tags:["sword","ampedBurst"]); burst.canCrit = false
            burst.statusMultiplier = 0.7
            hits += hits.filter { $0.formula == nil }.prefix(swordHits).map { parent in
                var h = burst
                if parent.tags?.contains("morph") == true { h.tags?.append("morph") }
                return h
            }
        }
        if w == 11 {
            if let index = hits.firstIndex(where: { $0.formula == "awakenedKinsect" }) {
                let colors = n.contains("3色") ? 3 : n.contains("2色") ? 2 : n.contains("1色") ? 1 : 0
                let species = SunbreakWeaponData.kinsectNames[c.kinsectSpecies]
                let type = species.contains("共闘") ? 1 : species.contains("粉塵") ? 2 : species.contains("速攻") ? 3 : 0
                let pair = SunbreakWeaponData.awakened[c.kinsectBlunt ? 1 : 0][type][colors]
                let h = made(pair[0],1,formula:"kinsect",label:"觉虫击")
                var bugs = Array(repeating:h,count:Int(pair[1]))
                if type == 2 { bugs.append(made(20,1,formula:"kinsect",label:"猎虫追击")) }
                if type == 3 { bugs += Array(repeating:made(20,1,formula:"kinsect",label:"猎虫追击"),count:4) }
                hits.replaceSubrange(index...index,with:bugs)
            }
            let species = SunbreakWeaponData.kinsectNames[c.kinsectSpecies]
            if c.extracts == 3 && species.contains("共闘") && !hits.contains(where: { $0.formula?.hasPrefix("kinsect") == true }) {
                let values: [String:[Double]] = ["飛び込み斬り":[15],"飛円斬り":[10,25],"強化二段斬り":[15,20,30],"強化回避斬り":[25],"突進回転斬り":[10,20,20],"四連印斬":[10,16,16,30],"鉄蟲糸技「降竜」":[60]]
                if let match = values.first(where: { n.contains($0.key) }) { hits += match.value.map { made($0,1,formula:"kinsect",label:"共斗猎虫") } }
            }
        }
        if hits.first?.formula == "bowAction" {
            let charge = Int(n.last.map(String.init) ?? "") ?? c.bowCharge
            let arrow = c.bowCharges[charge-1]
            if arrow < 0 { throw DexError("该武器没有这一蓄力阶段，请选择已有阶段。") }
            if charge == c.bowCharges.lastIndex(where: { $0 > 0 })! + 1 && c.bowLastChargeLocked && setup.sunbreakLevel("Bow Charge Plus") == 0 { throw DexError("该蓄力阶段尚未解锁，请添加解放弓的蓄力阶段。") }
            let id = arrow, kind = (id-1)/5
            hits = SunbreakWeaponData.arrows[id-1].map { mv in
                var h = made(mv,1,label:["连射箭","贯穿箭","扩散箭"][kind],tags:["bowArrow","projectile","charged","draw",["normalAmmo","pierceAmmo","spreadAmmo"][kind]] + (n.contains("にらみ") ? ["silkbind"] : []))
                h.damageType = 2; return h
            }
            if kind == 1 { hits = Array(repeating:hits,count:c.piercingHits).flatMap { $0 } }
        } else if n.contains("貫通") || n.contains("竜の一矢") { hits = Array(repeating:hits,count:c.piercingHits).flatMap { $0 } }
        if w == 14 && c.bowStake && hits.contains(where: { ($0.tags ?? []).contains("bowArrow") || ($0.tags ?? []).contains("dragonPiercer") }) {
            let piercing = hits.contains { ($0.tags ?? []).contains("pierceAmmo") || ($0.tags ?? []).contains("dragonPiercer") }
            let arrows = piercing ? Array(repeating:hits[0],count:3) : Array(hits.prefix(12))
            hits += arrows.map { source in var h = source; h.motionValue = (h.motionValue * 0.5).rounded(); h.elementMultiplier *= 0.7; h.label = "甲箭追击"; h.tags = (h.tags ?? []) + ["bowStake"]; return h }
        }
        if w == 6 && c.shockwave {
            let count = hits.filter { $0.formula == nil }.count
            hits += Array(repeating:made(4,1.5,formula:"rawFixedSharp",label:"响打追击",tags:["sound"]),count:count)
        }
        if w == 5 && c.impactBurst && hits.contains(where:{ ($0.tags ?? []).contains("charged") }) {
            let level = n.contains("3") || n.contains("おろし") ? 3 : n.contains("2") || n.contains("アッパー") ? 2 : 1
            var follow = made([12.0,14,15][level-1],0,label:"冲击爆裂追击")
            follow.damageType = 1; follow.canCrit = false
            let count = n.contains("重ね") ? (n.contains("おろし") ? 2 : 1) : hits.count
            hits += Array(repeating:follow,count:count)
        }
        if w == 12 && c.rapidFire && !n.contains("粉塵") {
            let count = n.contains("貫通") && n.contains("LV") || n.contains("通常弾") || n.contains("散弾") && !n.contains("拡散弾") || ["火炎弾","水冷弾","電撃弾","氷結弾"].contains(n.replacingOccurrences(of:"(属性リロード)",with:"")) ? 3 : 2
            hits = Array(repeating:hits,count:count).flatMap { $0 }
            for i in hits.indices { hits[i].physicalMultiplier *= 0.7; hits[i].elementMultiplier *= 0.5; hits[i].tags = (hits[i].tags ?? []) + ["rapidFire"] }
        }
        // No active GP/no loaded phial is a real zero-damage state, not an unparsed row.
        if hits.isEmpty { hits = [made(0,formula:"rawFixed",label:"当前状态无追加伤害")] }
        return hits
    }

    public static func calculate(_ base: DamageInput, motion: WeaponMotion, hitzones: [Double]?, setup: DamageSkillSetup) throws -> DamageSequenceResult {
        if let reason = motion.unavailable { throw DexError(reason) }
        guard motion.weaponType == base.weaponType, !motion.hits.isEmpty, (1...1000).contains(base.hits) else { throw DexError("请选择当前武器的动作及有效的重复次数。") }
        let c = setup.sunbreak ?? SunbreakSetup(); try c.validate(); try setup.dango?.validate()
        if base.weaponType == 14, c.bowCoating != 0, let available = c.bowCoatings, !available.contains(c.bowCoating) {
            throw DexError("当前武器不能装填所选瓶，请换成该武器可用的瓶。")
        }
        guard (0...6).contains(base.sharpness), motion.hits.allSatisfy({ (0...2).contains($0.damageType) }) else { throw DexError("斩味或动作伤害类型无效。") }
        if let hitzones { guard hitzones.count == 3 && hitzones.allSatisfy({ $0.isFinite && (0...100).contains($0) }) else { throw DexError("请检查斩击、打击与弹肉质。") } }
        let hits = try expand(motion,setup:setup), w = base.weaponType, name = motion.name
        var results: [DamageResult] = [], inputs: [DamageInput] = [], notes: [String] = []
        var status = 0.0, stun = 0.0, exhaust = 0.0
        func addNote(_ text: String) { if !notes.contains(text) { notes.append(text) } }
        let skill = setup.sunbreakLevel
        for source in hits {
            let formula = source.formula ?? "ordinary", tags = Set(source.tags ?? [])
            let insect = formula == "kinsect" || formula == "kinsectFixed"
            let item = ["bomb","kunai","intrepid","hellfire"].contains(formula)
            let powder = tags.contains("powder")
            var input = base, perHitSetup = setup
            input.hits = 1; input.motionValue = source.motionValue; input.elementMotion = source.elementMultiplier
            input.physicalHitzone = hitzones?[source.damageType] ?? base.physicalHitzone
            if formula == "elementAmmo" { input.element = source.elementType ?? 0; input.elementValue = source.fixedElement ?? 0 }
            if w == 9 && tags.contains("sword") && c.phialType == 4 { input.element = 5; input.elementValue = c.phialValue }
            if let zones = c.elementHitzones, zones.count == 5, input.element > 0 { input.elementHitzone = zones[input.element-1] }
            // Buildup Boost is evaluated per hit and per proc below, including phials.
            perHitSetup.selections.removeAll { $0.id == "Buildup Boost" }
            let noSneak = powder || formula == "stake" || tags.contains("slicingBurst") || (formula == "ammoFixed" && !tags.contains("wyvernAmmo"))
            if noSneak { perHitSetup.selections.removeAll { $0.id == "Sneak Attack" } }
            if !["ordinary","elementAmmo","rawFixedSharp"].contains(formula) {
                perHitSetup.selections.removeAll { $0.id == "Grinder (S)" }
            }
            if formula != "ordinary" && formula != "elementAmmo" || tags.contains("slicingBurst") || tags.contains("ampedBurst") {
                if var meal = perHitSetup.dango { meal.slots.removeAll { [14,20].contains($0.skillID) }; while meal.slots.count < 3 { meal.slots.append(DangoSelection()) }; perHitSetup.dango = meal }
            }
            let resolved = try DamageSkillEngine.resolve(input,game:.sunbreak,setup:perHitSetup,damageType:source.damageType,motionHit:source)
            input = resolved.input
            for note in resolved.notes { addNote(note) }
            input.physicalMultiplier *= source.physicalMultiplier
            let rawSharp = w < 12 ? DamageCalculator.rawSharpness[base.sharpness] : 1
            let elemSharp = w < 12 ? DamageCalculator.elementSharpness[base.sharpness] : 1
            if let sharp = source.rawSharpness { input.physicalMultiplier *= sharp / rawSharp }
            if let sharp = source.elementalSharpness { input.elementMultiplier *= sharp / elemSharp }
            switch formula {
            case "rawFixedSharp", "rawFixed", "impactPhial", "elementPhial", "ammoFixed":
                input.physicalHitzone = 100; input.affinity = 0
                if formula != "rawFixedSharp" { input.physicalMultiplier /= rawSharp }
                if formula != "rawFixedSharp" { input.elementMultiplier /= elemSharp }
                if formula == "rawFixed" || formula == "impactPhial" { input.elementValue = 0 }
            case "shell", "stake":
                if base.sharpness == 0 { throw DexError("红斩不能炮击／发射龙杭；请恢复斩味，或选择纯刺击动作。") }
                input.attack = 100; input.affinity = 0; input.elementValue = 0
                if formula == "shell" { input.physicalHitzone = 100 }
                input.physicalMultiplier = base.physicalMultiplier / rawSharp * (base.sharpness == 1 ? 0.75 : 1)
                input.elementMultiplier = base.elementMultiplier / elemSharp * (base.sharpness == 1 ? 0.75 : 1)
                if tags.contains("groundSplitter") { input.physicalMultiplier *= 1.2; input.elementMultiplier *= 1.2 }
                if formula == "shell" { input.physicalMultiplier *= factor(skill("Sneak Attack"),[1.05,1.1,1.2]) }
            case "kinsect", "kinsectFixed":
                input = base; input.hits = 1; input.attack = c.kinsectPower; input.affinity = 0
                input.motionValue = source.motionValue; input.elementMotion = source.elementMultiplier
                input.physicalHitzone = formula == "kinsectFixed" ? 100 : hitzones?[c.kinsectBlunt ? 1 : 0] ?? base.physicalHitzone
                input.physicalMultiplier = base.physicalMultiplier / rawSharp
                input.elementMultiplier = base.elementMultiplier / elemSharp
                if c.kinsectBlunt || formula == "kinsectFixed" { input.elementValue = 0 }
                addNote("猎虫使用所选虫种与武器猎虫等级的力量；只继承武器基础属性，忽略猎人攻击／会心／属性技能。")
            case "bomb", "kunai", "intrepid", "hellfire":
                input = base; input.hits = 1; input.attack = 100; input.motionValue = source.motionValue
                input.affinity = 0; input.elementValue = 0; input.physicalHitzone = 100
                input.physicalMultiplier = 1 / rawSharp
                if formula == "bomb" {
                    let pyro = setup.dango?.level(9) ?? 0
                    if name == "大桶爆弹" && pyro >= 2 { input.motionValue = 150 }
                    if name == "大桶爆弹" && pyro == 1 { input.physicalMultiplier *= 1.3 }
                    if (name == "大桶爆弹 G" || name == "支给用大桶爆弹") && pyro >= 3 { input.physicalMultiplier *= pyro == 3 ? 1.5 : 2 }
                    input.physicalMultiplier *= factor(skill("Bombardier"),[1.1,1.2,1.3])
                    if c.questRank == 2 { input.physicalMultiplier *= 1.6 }
                    if name == "小桶爆弹" && setup.dango?.level(34) == 4 { addNote("投掷术 Lv.4：腾讯表记小桶命中 ×3，kuroyonhon 实测爆炸伤害不变；当前爆炸按已验证的原伤害计算。") }
                } else if formula == "kunai" {
                    input.physicalHitzone = hitzones?[0] ?? base.physicalHitzone
                    input.physicalMultiplier *= factor(setup.dango?.level(34) ?? 0,[1.4,1.5,1.6,1.7])
                } else if formula == "hellfire" {
                    input.motionValue = c.questRank == 2 ? 80 : 50
                    if skill("Hellfire Cloak") >= 2 { input.physicalMultiplier *= 1.2 }
                } else if skill("Intrepid Heart") < 2 { throw DexError("刚心爆炸需要刚心 Lv.2。") }
            default: break
            }
            if let fire = source.fixedElement, formula != "elementAmmo" {
                input.element = source.elementType ?? 1; input.elementValue = fire; input.elementMotion = source.elementMultiplier
                // Fixed fire belongs to the attack, not to the weapon's elemental panel.
                if formula != "shell" { input.elementMultiplier = base.elementMultiplier / elemSharp }
                if let zones = c.elementHitzones, zones.count == 5 { input.elementHitzone = zones[(source.elementType ?? 1)-1] }
            }
            if formula == "elementAmmo" {
                input.elementValue *= input.attack / 100
                if name.contains("属性リロード") { input.elementMultiplier *= 1.1 }
                if c.fanningManeuver { input.elementMultiplier *= 1.1 }
            }
            if !insect && !item && !powder {
                let frost = min(skill("Frostcraft"),setup.sunbreakState("Frostcraft"))
                if frost > 0 {
                    let table: [Double] = w < 12 ? [1.05,1.2,1.3] : w == 14 ? [1.05,1.2,1.25] : tags.contains("cluster") || tags.contains("wyvernAmmo") || name.contains("起爆竜弾") || name.contains("反撃竜弾") ? [1.05,1.1,1.15] : [1.1,1.2,1.25]
                    input.physicalMultiplier *= table[frost-1]; input.elementMultiplier *= table[frost-1]
                }
                if tags.contains("morph") { input.physicalMultiplier *= factor(skill("Rapid Morph"),[1,1.1,1.2]) }
                if tags.contains("sound") && skill("Horn Maestro") > 0 { input.physicalMultiplier *= 1.1 }
                if tags.contains("sword") {
                    if c.phialType == 1 { input.physicalMultiplier *= 1.15 }
                    if c.phialType == 5 { input.elementMultiplier *= 1.45 }
                    if c.phialType == 5 && name.contains("属性充填カウンター") && !tags.contains("ampedBurst") { input.elementMultiplier *= 1.45 }
                }
                if tags.contains("charged") {
                    let lv = skill("Charge Master")
                    let table: [Double]
                    switch w {
                    case 1,10: table = [1.1,1.3,1.5]
                    case 2: table = [1.1,1.2,1.3]
                    case 3: table = [1.5,1.75,2]
                    case 7,8: table = [1.3,1.5,1.75]
                    case 5: table = [1.1,1.15,1.2]
                    case 13: table = tags.contains("wyvernAmmo") ? [1.5,1.75,2] : [1.05,1.1,1.15]
                    default: table = [1.05,1.1,1.15]
                    }
                    input.elementMultiplier *= factor(lv,table)
                }
                if (tags.contains("projectile") || tags.contains("dragonPiercer")) && !tags.contains("noDistance") {
                    input.physicalMultiplier *= [0.8,1,w == 14 ? 0.2 : 0.1][c.distance]
                }
                for (tag,id) in [("normalAmmo","Normal/Rapid Up"),("pierceAmmo","Pierce Up"),("spreadAmmo","Spread Up")] where tags.contains(tag) {
                    input.physicalMultiplier *= factor(skill(id),[1.05,1.1,1.2])
                }
                if tags.contains("specialAmmo") || tags.contains("dragonPiercer") { input.physicalMultiplier *= factor(skill("Special Ammo Boost"),[1.1,1.2]) }
                if tags.contains("rapidFire") { let f = factor(skill("Rapid Fire Up"),[1.05,1.1,1.2]); input.physicalMultiplier *= f; input.elementMultiplier *= f }
                if w == 12 && c.stepShot && !tags.contains("specialAmmo") && !name.contains("鉄蟲") { input.physicalMultiplier *= 1.1; input.elementMultiplier *= 1.1 }
                if w == 12 && c.criticalFirepower && c.distance == 1 && tags.contains("projectile") {
                    input.physicalMultiplier *= tags.contains("normalAmmo") ? 1.3 : tags.contains("spreadAmmo") && name.contains("散弾") && !name.contains("放散") ? 1.2 : tags.contains("pierceAmmo") || tags.contains("elementAmmo") || name.contains("放散") ? 1.1 : 1.2
                }
                if w == 13 {
                    for level in 1...3 where name.contains("溜め\(level)") { let f = [1.5,1.8,2.2][level-1]; input.physicalMultiplier *= f; input.elementMultiplier *= f }
                }
                if w == 14 { applyBow(&input, source: source, name: name, setup:setup) }
                if c.elementMelody && (source.fixedElement == nil || formula == "elementAmmo") { input.elementValue *= 1.1 }
                if formula == "ordinary", (w < 12 || source.damageType == 1 || w == 14 && source.damageType == 0), !tags.contains("projectile") {
                    let mind = skill("Mind's Eye")
                    if mind > 0 && input.physicalHitzone * (source.rawSharpness ?? rawSharp) * source.physicalMultiplier < 45 {
                        if mind == 1 { input.physicalProcChance = 0.5; input.physicalProcMultiplier = 1.1 }
                        else { input.physicalMultiplier *= mind == 2 ? 1.15 : 1.3 }
                    }
                }
            }
            if !source.canCrit || formula != "ordinary" && formula != "elementAmmo" { input.affinity = 0 }
            let artillery = tags.contains("artillery") || formula == "ammoFixed" && (tags.contains("sticky") || tags.contains("wyvernAmmo"))
            if artillery { let f = factor(skill("Artillery"),[1.1,1.2,1.3]); input.physicalMultiplier *= f; if formula == "shell" { input.elementMultiplier *= f } }
            var branches: [(Double,Double)] = [(1,1)]
            if artillery, let lv = setup.dango?.level(24), lv > 0 {
                let shell = formula == "shell", impact = formula == "impactPhial"
                let low = shell ? (lv == 1 ? 1.05 : 1.1) : tags.contains("sticky") && lv <= 2 ? 1.1 : lv == 1 ? 1.1 : 1.15
                let high = shell ? 1.15 : lv == 3 ? 1.2 : 1.25
                let chance = lv < 3 ? 0.0 : lv == 4 || impact ? 0.2 : 0.1
                branches = c.bombardierOutcome == 1 || chance == 0 ? [(1,low)] : c.bombardierOutcome == 2 ? [(1,high)] : [(1-chance,low),(chance,high)]
                addNote("团子炮击术按当前攻击类别分别取整后求期望；可在武器状态选择通常／强化结果。")
                if lv == 3 && !shell && !impact { addNote("Lv.3 弩弹炮击术强化率按 kuroyonhon 的 10% 计算；腾讯表为 20%，来源存在分歧。") }
                if shell && lv >= 3 { addNote("高等级团子炮击术的炮击强化率／倍率存在资料分歧；此处采用 kuroyonhon 表，逐击明细可核对通常与强化结果。") }
            }
            let buildup = !insect && !item && !powder ? SunbreakBuildup.calculate(source,weapon:w,name:name,setup:setup) : SunbreakBuildup()
            if c.drawAttack && tags.contains("draw") && skill("Punishing Draw") > 0 { addNote("拔刀术【力】的攻击加算已计入；武器别眩晕参数仍有疑义，积蓄栏不含其额外眩晕。") }
            let boost = skill("Buildup Boost"), probability = boost > 0 ? buildup.boostChance : 0
            let boostBranches = probability > 0 ? [(1-probability,1.0),(probability,factor(boost,[1.1,1.15,1.2]))] : [(1.0,1.0)]
            let combined = branches.flatMap { food in boostBranches.filter { $0.0 > 0 }.map { (food.0 * $0.0, food.1, $0.1) } }
            let branchResults = try combined.map { chance,food,boost -> (Double,DamageResult) in
                var adjusted = input; adjusted.physicalMultiplier *= food * boost
                if formula == "shell" { adjusted.elementMultiplier *= food }
                var result = try DamageCalculator.calculate(adjusted,game:.sunbreak,allowsElementalAmmo:true)
                if !source.canCrit || formula != "ordinary" && formula != "elementAmmo" { result.critical = result.normal; result.negative = result.normal; result.expected = result.normal; result.expectedTotal = result.normal.total }
                return (chance,result)
            }
            var result = branchResults[0].1
            func weighted(_ key: KeyPath<DamageResult,DamageResult.Hit>) -> DamageResult.Hit { .init(physical:branchResults.reduce(0){$0+$1.0*$1.1[keyPath:key].physical},element:branchResults.reduce(0){$0+$1.0*$1.1[keyPath:key].element}) }
            result.normal = weighted(\.normal); result.critical = weighted(\.critical); result.negative = weighted(\.negative); result.expected = weighted(\.expected); result.expectedTotal = result.expected.total
            results.append(result); inputs.append(input)
            status += buildup.status; stun += buildup.stun; exhaust += buildup.exhaust
            if probability > 0 { addNote("积蓄时攻击强化按各击的异常积蓄概率分支取整；状态异常必定累积、异常弹／瓶、减气瓶会自动改变触发率。") }
        }
        func sum(_ key: KeyPath<DamageResult,DamageResult.Hit>) -> DamageResult.Hit { .init(physical:results.reduce(0){$0+$1[keyPath:key].physical},element:results.reduce(0){$0+$1[keyPath:key].element}) }
        let first = results[0], expected = sum(\.expected)
        let total = DamageResult(normal:sum(\.normal),critical:sum(\.critical),negative:sum(\.negative),expected:expected,trueAttack:first.trueAttack,trueElement:first.trueElement,expectedTotal:expected.total * Double(base.hits))
        return .init(hits:results,total:total,effectiveInputs:inputs,skillNotes:notes,calculatedHits:hits,statusBuildup:status,stunBuildup:stun,exhaustBuildup:exhaust)
    }

    private static func applyBow(_ input: inout DamageInput, source: MotionHit, name: String, setup: DamageSkillSetup) {
        let c = setup.sunbreak ?? SunbreakSetup(), tags = Set(source.tags ?? []), arrow = source.damageType == 2
        let charge = name.last.flatMap { Int(String($0)) } ?? c.bowCharge
        if tags.contains("bowArrow") || tags.contains("dragonPiercer") {
            input.physicalMultiplier *= [0.65,1,1.25,1.35][charge-1]
            input.elementValue = floor(input.elementValue * [0.8,1,1.1,1.2][charge-1] + 0.1 + 1e-8)
            if tags.contains("dragonPiercer") { input.elementMotion /= [0.8,1,1.1,1.2][charge-1] }
        }
        if name.contains("にらみ撃ち") && arrow { input.physicalMultiplier *= 1.3; input.elementMultiplier *= 1.3 }
        let coating = !tags.contains("stakePlant") && !tags.contains("piercingBind")
        if c.bowCoating == 1 && coating { input.physicalMultiplier *= arrow ? 1.35 : 1.38 }
        if c.bowCoating == 2 && coating {
            let bladescale = setup.sunbreakLevel("Bladescale Hone") > 0
            if arrow {
                if c.distance != 2 { input.physicalMultiplier *= (bladescale ? 1.3 : 1.2) / [0.8,1,0.2][c.distance] }
            } else { input.physicalMultiplier *= (bladescale ? 1.3 : 1.25) * 1.32 }
        }
        if c.bowCoating >= 3 && coating { input.elementValue = 0 }
        if c.boltBoost && tags.contains("bowArrow") && c.distance == 1 { input.physicalMultiplier *= 1.15; input.elementMultiplier *= 1.1 }
    }
}
