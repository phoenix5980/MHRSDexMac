import Foundation

/// Current combat conditions, separate from immutable weapon base stats. The
/// containing session field is optional, so pre-0.4 sessions retain every input.
public struct SunbreakSetup: Codable, Sendable {
    public var shellingID = 8 // catalog: normal 1...8, wide 9...16, long 17...24
    public var phialType = 7 // catalog: power 1, para 2, poison 3, dragon 4, element 5, exhaust 6, impact 7
    public var phialValue = 0.0
    public var shieldCharged = false
    public var swordCharged = false
    public var phialCount = 5
    public var switchAxeAmped = false
    public var kinsectSpecies = 0
    public var kinsectBlunt = false
    public var kinsectLevel = 1
    public var extracts = 1 // 0 none, 1 red, 2 red+white, 3 triple
    public var bowCharges = [1,2,3,4]
    public var bowLastChargeLocked = false
    public var bowCoatings: [Int]? // available coating IDs from the weapon
    public var bowCoating = 0 // none, power, close, poison, para, sleep, blast, exhaust
    public var bowCharge = 3
    public var bowStake = false
    public var absolutePowerShot = false
    public var boltBoost = false
    public var rapidFire = false
    public var piercingHits = 1
    public var distance = 1 // too close, critical, far
    public var criticalFirepower = false
    public var stepShot = false
    public var barrel = false
    public var fanningManeuver = false
    public var herculeanDraw = false
    public var powerSheathe = false
    public var longSwordGauge = 0
    public var anchorRage = 0
    public var spiralThrust = false
    public var eruptingCannon = false
    public var shockwave = false
    public var impactBurst = false
    public var drawWindow = false
    public var drawAttack = false
    public var attackMelody = 0 // none, Attack Up, Infernal Melody (exclusive)
    public var elementMelody = false
    public var affinityMelody = false
    public var resistanceMelody = false
    public var questRank = 2 // low, high, master: item/hellfire rank correction
    public var resistances = [0.0,0,0,0,0] // armor base, before skills/meal/conversion
    public var conversionBlueBuff = false
    public var statusType = 0 // 6 poison, 7 paralysis, 8 sleep, 9 blast
    public var statusValue = 0.0
    public var hiddenPoison = 0.0 // Flaming Espinas: independent of elemental augmentation
    public var statusProc = 0 // expectation, inactive, active
    public var bombardierOutcome = 0 // expectation, ordinary, boosted
    public var baseWeaponAttack: Double? // pre-augmentation base for barrel's rounding
    public var armorSkillLevels: [String: Int]? // Stormsoul boosts only innate armor skills
    public var elementHitzones: [Double]?
    public init() {}

    public func validate() throws {
        guard (1...24).contains(shellingID), (1...7).contains(phialType), (0...5).contains(phialCount),
              (0..<SunbreakWeaponData.kinsectPower.count).contains(kinsectSpecies), (1...15).contains(kinsectLevel),
              (0...3).contains(extracts), bowCharges.count == 4, bowCharges.contains(where: { $0 > 0 }), bowCharges.allSatisfy({ $0 == -1 || (1...15).contains($0) }),
              (0...7).contains(bowCoating), (1...4).contains(bowCharge), (1...100).contains(piercingHits),
              (0...2).contains(distance), (0...3).contains(longSwordGauge), (0...3).contains(anchorRage),
              resistances.count == 5, resistances.allSatisfy({ $0.isFinite && (-100...100).contains($0) }),
              (0...9).contains(statusType), statusValue.isFinite, (0...1000).contains(statusValue),
              phialValue.isFinite, (0...1000).contains(phialValue), (0...2).contains(statusProc), (0...2).contains(bombardierOutcome),
              hiddenPoison.isFinite, (0...1000).contains(hiddenPoison),
              (0...2).contains(attackMelody), (0...2).contains(questRank),
              baseWeaponAttack == nil || (baseWeaponAttack!.isFinite && (0...100_000).contains(baseWeaponAttack!)),
              elementHitzones == nil || (elementHitzones!.count == 5 && elementHitzones!.allSatisfy { $0.isFinite && (0...100).contains($0) })
        else { throw DexError("请检查武器状态、瓶数、猎虫、箭型和防具基础耐性。") }
    }
    public static var kinsectNames: [String] { SunbreakWeaponData.kinsectNames }
    public var kinsectPower: Double { SunbreakWeaponData.kinsectPower[kinsectSpecies][kinsectLevel - 1] }

    public mutating func loadWeapon(_ fields: Row) {
        let shell = fields.int("GLShot_ID")
        if (1...24).contains(shell) { shellingID = shell }
        let phial = fields.int("AxePhial_ID")
        if (1...7).contains(phial) { phialType = phial }
        phialValue = max(0,fields.double("AxePhial_Pt"))
        if fields.int("IGKinsectLv") > 0 { kinsectLevel = min(15, fields.int("IGKinsectLv")) }
        if fields.int("Wpn_Type_ID") == 14 {
            bowCharges = (1...4).map { let value = fields.int("BowCharge\($0)_ID"); return (1...15).contains(value) ? value : -1 }
            bowLastChargeLocked = fields.int("SharpP1") > 0
        }
        statusType = fields.int("SpAtk1_ID") > 5 ? fields.int("SpAtk1_ID") : 0
        statusValue = statusType > 0 ? fields.double("SpAtk1_Pt") : 0
        let hidden: [Int:Double] = [161:40,398:28,729:32,1010:20,1311:30,1551:25,1875:24,2026:28,2367:28,2592:30,2915:24]
        hiddenPoison = hidden[fields.int("Wpn_ID")] ?? 0
        baseWeaponAttack = fields.double("Atk")
    }
}

extension DamageSkillSetup {
    public func sunbreakLevel(_ id: String) -> Int {
        let selection = selections.filter { $0.id == id }.max { $0.level < $1.level }
        guard let selection, let definition = DamageSkillEngine.definitions(for: .sunbreak).first(where: { $0.id == id }),
              !definition.conditional || (selection.state > 0 && selection.state < definition.states.count) else { return 0 }
        let storm = selections.first { $0.id == "Stormsoul" }?.level ?? 0
        let innate = sunbreak?.armorSkillLevels?[id] ?? 0
        return min(definition.maxLevel, max(0, selection.level) + (id != "Stormsoul" && innate > 0 && storm >= 4 ? min(2,storm-3) : 0))
    }
    public func sunbreakState(_ id: String) -> Int { selections.first { $0.id == id }?.state ?? 0 }
}
