import Foundation

/// Sunbreak's final weapon augmentation rules. Bonuses are added to the weapon
/// BEFORE skill multipliers. Expansion bonuses are cumulative totals, not sums.
public struct WeaponAugmentation: Codable, Sendable {
    public var enabled = false
    public var expansionLevel = 0 // 3 initial slots + up to 7 expansions
    public var attackLevel = 0
    public var affinityLevel = 0
    public var elementLevel = 0
    public var statusLevel = 0
    public var sharpnessLevel = 0
    public var rampageLevel = 0
    public var shellingLevel = 0
    public init() {}

    public var capacity: Int { 3 + expansionLevel }
    public var slotsUsed: Int {
        2 * attackLevel + ([0,3,6,8][safe: affinityLevel] ?? 0) + elementLevel + 2 * statusLevel
        + ([0,3,5,7,9][safe: sharpnessLevel] ?? 0) + ([0,4,7][safe: rampageLevel] ?? 0)
        + ([0,2,3][safe: shellingLevel] ?? 0)
    }
    public static func elementBonus(weaponType: Int, level: Int, dualElementStatus: Bool = false) -> Int {
        let table: [Int]
        if dualElementStatus { table = [0,3,6,9,12,15,18,21,24] }
        else if [1,5].contains(weaponType) { table = [0,5,10,15,20,25,33,43,55] }
        else if [7,8].contains(weaponType) { table = [0,3,6,10,14,18,24,32,42] }
        else { table = [0,3,6,9,12,15,20,27,35] }
        return table[safe: level] ?? 0
    }
    public func resolve(_ base: DamageInput, hasStatus: Bool) throws -> AugmentedWeapon {
        guard enabled else { return AugmentedWeapon(input: base) }
        guard (0...7).contains(expansionLevel), (0...4).contains(attackLevel), (0...3).contains(affinityLevel),
              (0...8).contains(elementLevel), (0...4).contains(statusLevel), (0...4).contains(sharpnessLevel),
              (0...2).contains(rampageLevel), (0...2).contains(shellingLevel), (1...14).contains(base.weaponType) else {
            throw DexError("请检查武器怪异炼化等级。")
        }
        guard slotsUsed <= capacity else { throw DexError("怪异炼化占用 \(slotsUsed) 槽，超过已解锁的 \(capacity) 槽。请降低强化等级或扩张槽位。") }
        let bowgun = [12,13].contains(base.weaponType), melee = base.weaponType < 12
        let elemental = base.element > 0 && !bowgun
        let dual = base.weaponType == 4 && elemental && hasStatus
        guard elementLevel == 0 || elemental else { throw DexError("当前武器不适用属性强化；弩的属性弹使用独立公式。") }
        guard statusLevel == 0 || (hasStatus && !dual && !bowgun) else { throw DexError("异常强化只适用于异常武器；双属性双刀使用属性／异常共同强化。") }
        guard sharpnessLevel == 0 || melee else { throw DexError("远程武器没有斩味强化。") }
        guard shellingLevel == 0 || base.weaponType == 8 else { throw DexError("只有铳枪可以选择炮击等级强化。") }
        var raw = 0, element = 0
        let index = expansionLevel
        switch base.weaponType {
        case 12: raw = [0,0,2,2,4,4,7,10][index]
        case 13: raw = [0,0,5,5,10,10,15,20][index]
        case 14: raw = [0,0,3,3,6,6,10,15][index]
        default:
            raw = (elemental ? [0,0,5,5,15,15,15,25] : [0,0,5,10,20,20,30,40])[index]
            if elemental {
                let unit = dual ? 9 : [1,5].contains(base.weaponType) ? 10 : [7,8].contains(base.weaponType) ? 7 : 6
                element = [0,0,0,unit,unit,unit,unit*3,unit*3][index]
            }
        }
        var result = AugmentedWeapon(input: base)
        result.attackBonus = raw + 5 * attackLevel
        result.elementBonus = element + Self.elementBonus(weaponType: base.weaponType, level: elementLevel, dualElementStatus: dual)
        result.affinityBonus = affinityLevel * 5
        result.statusBonus = dual ? elementLevel * 3 : statusLevel * (base.weaponType == 1 ? 6 : [4,14].contains(base.weaponType) ? 3 : 4)
        result.sharpnessExtension = (melee ? [0,0,0,0,0,10,10,20][index] : 0) + [0,10,20,30,50][sharpnessLevel]
        result.input.attack += Double(result.attackBonus)
        result.input.elementValue += Double(result.elementBonus)
        result.input.affinity = min(100, base.affinity + Double(result.affinityBonus))
        return result
    }
}

public struct AugmentedWeapon: Sendable {
    public var input: DamageInput
    public var attackBonus = 0
    public var elementBonus = 0
    public var affinityBonus = 0
    public var statusBonus = 0
    public var sharpnessExtension = 0
    public init(input: DamageInput) { self.input = input }
}
