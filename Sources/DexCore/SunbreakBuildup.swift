import Foundation

/// Buildup is not HP damage. Values retain fractions; the native weapon panel
/// is rounded before motion/charge modifiers. Ammo/coatings use their own base.
/// Datamine: Dtlnor/aradi workbook, Bow 57-105, Arrow 23-39, Ammo 53-60.
struct SunbreakBuildup {
    var status = 0.0
    var stun = 0.0
    var exhaust = 0.0
    var boostChance = 0.0

    static func calculate(_ hit: MotionHit, weapon: Int, name: String, setup: DamageSkillSetup) -> Self {
        let c = setup.sunbreak ?? SunbreakSetup(), skill = setup.sunbreakLevel
        let tags = Set(hit.tags ?? []), formula = hit.formula ?? "ordinary"
        let ordinary = formula == "ordinary" || weapon == 9 && formula == "rawFixedSharp"
        let bow = weapon == 14 && ordinary && !tags.contains("stakePlant") && !tags.contains("piercingBind")
        let shot = tags.contains("bowArrow") || tags.contains("dragonPiercer")
        let charge = name.last.flatMap { Int(String($0)) } ?? c.bowCharge
        var result = Self(stun:hit.stun ?? 0,exhaust:hit.exhaust ?? 0)
        var type = hit.statusType ?? (ordinary ? c.statusType : 0)
        var value = hit.statusValue ?? (ordinary ? c.statusValue : 0)
        var chance = hit.statusValue == nil ? (c.statusProc == 1 ? 0 : c.statusProc == 2 || skill("Status Trigger") > 0 ? 1 : 1.0/3) : 1
        var multiplier = hit.statusMultiplier ?? hit.elementMultiplier
        var nativePanel = hit.statusValue == nil
        if ordinary && c.hiddenPoison > 0 { type = 6; value = c.hiddenPoison }
        if weapon == 9 && ordinary && tags.contains("sword") {
            if c.phialType == 2 || c.phialType == 3 { type = c.phialType == 2 ? 7 : 6; value = c.phialValue }
            if c.phialType == 6 { result.exhaust += c.phialValue * multiplier; result.boostChance = c.phialValue > 0 ? 1 : 0 }
        }
        if tags.contains("exhaustAmmo") { result.boostChance = 1 }
        if bow && c.bowCoating >= 3 {
            type = c.bowCoating <= 6 ? c.bowCoating + 3 : 0
            chance = 1; nativePanel = false
            // Coating amount is per arrow. It is independent of its damage MV.
            let id = c.bowCharges[charge-1]
            let amounts: [Double] = [13,7,5,4,4, 5,4,4,4,4, 5,6,4,4,4]
            value = tags.contains("dragonPiercer") ? 4 : tags.contains("bowArrow") && id > 0 ? amounts[id-1] : 13
            multiplier = 1
            if shot { multiplier *= type == 6 ? [0.8,1,1.35,1.55][charge-1] : [0.8,1,1.25,1.35][charge-1] }
            if hit.damageType != 2 { multiplier *= [3:3.5,4:3.0,5:3.0,6:2.5][c.bowCoating] ?? 1 }
            if c.bowCoating == 7 {
                result.exhaust += hit.damageType == 2 ? 8 : 16
                result.stun += hit.damageType == 2 ? 4 : 10
                result.boostChance = 1
            }
        }
        let absolute = c.absolutePowerShot && (name.contains("剛射") || name.contains("剛連射"))
        if bow && absolute && tags.contains("bowArrow") { result.exhaust += 8; result.stun += 4 }
        if bow && c.boltBoost && c.distance == 1 && tags.contains("bowArrow") {
            multiplier *= 1.1
            if c.bowCoating == 7 || absolute { result.exhaust += 4; result.stun += 2 }
        }
        if tags.contains("bowStake") { multiplier *= 0.7; result.stun *= 0.7; result.exhaust *= 0.7 }
        if (6...9).contains(type) && value > 0 && multiplier > 0 && !(skill("Dragonheart") > 0 && nativePanel) {
            let lv = skill(["Poison Attack","Paralysis Attack","Sleep Attack","Blast Attack"][type-6])
            var scale = SunbreakCombat.factor(lv,[1.05,1.1,1.2])
            scale *= SunbreakCombat.factor(skill("Coalescence"),[1.05,1.1,1.15])
            if type == 9 && skill("Teostra Blessing") >= 2 { scale *= 1.1 }
            let dereliction = skill("Dereliction")
            if dereliction > 0 && setup.scroll == 0 { scale *= 1 + 0.05 * Double(dereliction + setup.sunbreakState("Dereliction") - 1) }
            if weapon == 4 { scale *= setup.dualBladeMode == 1 ? 1.2 : setup.dualBladeMode == 2 ? 1.35 : 1 }
            value *= scale
            if lv > 0 { value += [1.0,2,5][lv-1] }
            if let meal = setup.dango, meal.level(10) > 0 { value += Double(meal.level(10)+1) }
            let frenzy = skill("Bloodlust")
            if frenzy > 0 && setup.sunbreakState("Bloodlust") == 1 { value += [5.0,7,10][frenzy-1] }
            if nativePanel { value = floor(value + 0.1 + 1e-8) }
            if bow && shot && nativePanel { value = floor(value * [0.85,1,1.125,1.15][charge-1] + 0.1 + 1e-8) }
            if c.elementMelody { value *= 1.1 }
            if tags.contains("charged") { multiplier *= chargeMaster(weapon:weapon,level:skill("Charge Master")) }
            if weapon == 13 { for lv in 1...3 where name.contains("溜め\(lv)") { multiplier *= [1.5,1.8,2.2][lv-1] } }
            if tags.contains("rapidFire") { multiplier *= 0.5 }
            result.status = value * multiplier * chance
            result.boostChance = max(result.boostChance,chance)
        }
        result.stun *= SunbreakCombat.factor(skill("Slugger"),[1.2,1.3,1.4]) * SunbreakCombat.factor(setup.dango?.level(22) ?? 0,[1.05,1.1,1.15,1.2])
        result.exhaust *= SunbreakCombat.factor(skill("Stamina Thief"),[1.2,1.3,1.4])
        if tags.contains("rapidFire") { result.stun *= 0.5; result.exhaust *= 0.5 }
        return result
    }
    private static func chargeMaster(weapon: Int, level: Int) -> Double {
        let values: [Double]
        switch weapon {
        case 1,10: values = [1.1,1.3,1.5]
        case 2: values = [1.1,1.2,1.3]
        case 3: values = [1.2,1.3,1.5]
        case 7: values = [1.3,1.5,1.75]
        case 8: values = [1,1,1]
        default: values = [1.05,1.1,1.15]
        }
        return SunbreakCombat.factor(level,values)
    }
}
