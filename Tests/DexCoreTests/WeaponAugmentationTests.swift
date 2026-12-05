import XCTest
@testable import DexCore

final class WeaponAugmentationTests: XCTestCase {
    func testFullElementDualBladesAddsUnlockAndAugmentsBeforeSkills() throws {
        var base = DamageInput(); base.element = 4; base.elementValue = 64
        var setup = WeaponAugmentation(); setup.enabled = true; setup.expansionLevel = 7
        setup.elementLevel = 8; setup.attackLevel = 1
        let result = try setup.resolve(base, hasStatus: false)
        XCTAssertEqual(setup.slotsUsed, 10); XCTAssertEqual(setup.capacity, 10)
        XCTAssertEqual(result.input.attack, 330); XCTAssertEqual(result.input.elementValue, 117)
        XCTAssertEqual(result.sharpnessExtension, 20)
        XCTAssertEqual(base.elementValue, 64, "Recalculation must not repeatedly apply augmentation")
        var skills = DamageSkillSetup(); skills.selections = [.init(id: "Ice Attack", level: 5)]
        XCTAssertEqual(try DamageSkillEngine.resolve(result.input, game: .sunbreak, setup: skills).input.elementValue, 144)
        setup.enabled = false
        XCTAssertEqual(try setup.resolve(base, hasStatus: false).input.elementValue, 64)
        XCTAssertEqual(setup.elementLevel, 8, "Disabling preserves selected levels")
    }
    func testExpansionTablesDistinguishWeaponAndElementTypes() throws {
        var setup = WeaponAugmentation(); setup.enabled = true; setup.expansionLevel = 7
        var base = DamageInput(); base.element = 4
        for (weapon, attack, element) in [(1,25,30),(4,25,18),(5,25,30),(7,25,21),(8,25,21),(14,15,0)] {
            base.weaponType = weapon
            let result = try setup.resolve(base, hasStatus: false)
            XCTAssertEqual(result.attackBonus, attack); XCTAssertEqual(result.elementBonus, element)
        }
        base.weaponType = 4
        XCTAssertEqual(try setup.resolve(base, hasStatus: true).elementBonus, 27)
        setup.elementLevel = 8
        let dual = try setup.resolve(base, hasStatus: true)
        XCTAssertEqual(dual.elementBonus, 51); XCTAssertEqual(dual.statusBonus, 24)
        setup.elementLevel = 0; base.element = 0
        for (weapon, attack) in [(4,40),(12,10),(13,20),(14,15)] {
            base.weaponType = weapon
            XCTAssertEqual(try setup.resolve(base, hasStatus: false).attackBonus, attack)
        }
        base.weaponType = 4
        for (level, raw, sharp) in [(0,0,0),(1,0,0),(2,5,0),(3,10,0),(4,20,0),(5,20,10),(6,30,10),(7,40,20)] {
            setup.expansionLevel = level
            let result = try setup.resolve(base, hasStatus: false)
            XCTAssertEqual(result.attackBonus, raw); XCTAssertEqual(result.sharpnessExtension, sharp)
        }
    }
    func testSlotLimitsUnsupportedTypesAndSharpnessLength() throws {
        var base = DamageInput(); base.element = 4
        var setup = WeaponAugmentation(); setup.enabled = true
        setup.attackLevel = 2
        XCTAssertThrowsError(try setup.resolve(base, hasStatus: false))
        setup.expansionLevel = 7; setup.attackLevel = 0; setup.sharpnessLevel = 4
        let result = try setup.resolve(base, hasStatus: false)
        XCTAssertEqual(result.sharpnessExtension, 70); XCTAssertEqual(result.input.sharpness, base.sharpness)
        setup.affinityLevel = 1
        XCTAssertThrowsError(try setup.resolve(base, hasStatus: false))
        setup.affinityLevel = 0; base.weaponType = 14
        XCTAssertThrowsError(try setup.resolve(base, hasStatus: false))
        setup.sharpnessLevel = 0; setup.elementLevel = 1; base.element = 0
        XCTAssertThrowsError(try setup.resolve(base, hasStatus: false))
        setup.elementLevel = 0; setup.shellingLevel = 1
        XCTAssertThrowsError(try setup.resolve(base, hasStatus: false))
    }
}
