import XCTest
@testable import DexCore

final class DangoMealTests: XCTestCase {
    private func setup(_ slots: [DangoSelection]) -> DamageSkillSetup {
        var result = DamageSkillSetup(); var meal = DangoMeal()
        for (i, slot) in slots.enumerated() { meal.slots[i] = slot }
        result.dango = meal
        return result
    }

    func testBoosterUsesAllLevelsAndDoesNotReapplyToBase() throws {
        let base = DamageInput()
        for (level, addition) in [(1,6.0),(2,9),(3,12),(4,15)] {
            var skills = setup([.init(skillID: 28, level: level)])
            skills.selections = [.init(id: "Attack Boost", level: 7)]
            XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .sunbreak, setup: skills).input.attack, 340 + addition)
            skills.dango?.slots[0].active = false
            XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .sunbreak, setup: skills).input.attack, 340)
        }
        XCTAssertEqual(base.attack, 300)
    }

    func testFoodHeroicsReplacesArmorHeroicsAndRespectsCondition() throws {
        var skills = setup([.init(skillID: 3, level: 4)])
        skills.selections = [.init(id: "Attack Boost", level: 7), .init(id: "Heroics", level: 5, state: 1)]
        XCTAssertEqual(try DamageSkillEngine.resolve(DamageInput(), game: .sunbreak, setup: skills).input.attack, 445)
        skills.dango?.slots[0].level = 1
        XCTAssertEqual(try DamageSkillEngine.resolve(DamageInput(), game: .sunbreak, setup: skills).input.attack, 430)
        skills.dango?.slots[0].active = false
        XCTAssertEqual(try DamageSkillEngine.resolve(DamageInput(), game: .sunbreak, setup: skills).input.attack, 430)
    }

    func testTrainerSharesSeedGroupAndFeetOnlyBuffsLevelFour() throws {
        var skills = setup([.init(skillID: 30, level: 4), .init(skillID: 52, level: 4)])
        skills.mightSeed = true
        XCTAssertEqual(try DamageSkillEngine.resolve(DamageInput(), game: .sunbreak, setup: skills).input.attack, 330)
        skills.dango?.preferTrainer = true
        XCTAssertEqual(try DamageSkillEngine.resolve(DamageInput(), game: .sunbreak, setup: skills).input.attack, 335)
        skills.dango?.slots[1].level = 3
        XCTAssertEqual(try DamageSkillEngine.resolve(DamageInput(), game: .sunbreak, setup: skills).input.attack, 315)
    }

    func testMarksmanRoundsEachProcAndAffinityBranchBeforeAveraging() throws {
        var base = DamageInput(); base.weaponType = 14; base.attack = 113
        base.motionValue = 17; base.physicalHitzone = 47; base.affinity = 50
        base.element = 1; base.elementValue = 10
        let skills = setup([.init(skillID: 14, level: 4)])
        let result = try DamageCalculator.calculateSequence(base, game: .sunbreak, motion: nil, skills: skills, damageType: 2)
        // 113 × .17 × .47 = 9.0287. Rounded branches: 9/10, crit 11/12.
        XCTAssertEqual(result.total.normal.physical, 9.4, accuracy: 1e-10)
        XCTAssertEqual(result.total.critical.physical, 11.4, accuracy: 1e-10)
        XCTAssertEqual(result.total.expected.physical, 10.4, accuracy: 1e-10)
        XCTAssertEqual(result.total.expected.element, 2)
        var fixed = skills; fixed.dango?.marksmanOutcome = 1
        XCTAssertEqual(try DamageCalculator.calculateSequence(base, game: .sunbreak, motion: nil, skills: fixed, damageType: 2).total.normal.physical, 9)
        fixed.dango?.marksmanOutcome = 2
        XCTAssertEqual(try DamageCalculator.calculateSequence(base, game: .sunbreak, motion: nil, skills: fixed, damageType: 2).total.normal.physical, 10)
    }

    func testShotFoodOnlyChangesEligibleWeaponAndDamageType() throws {
        let skills = setup([.init(skillID: 14, level: 4), .init(skillID: 20, level: 4)])
        var base = DamageInput()
        for (weapon, type, proc, multiplier) in [(4,0,false,1.0),(14,2,true,1),(12,2,true,1.075),(13,2,true,1.075),(12,1,false,1)] {
            base.weaponType = weapon
            let result = try DamageSkillEngine.resolve(base, game: .sunbreak, setup: skills, damageType: type).input
            XCTAssertEqual(result.physicalProcChance != nil, proc)
            XCTAssertEqual(result.physicalMultiplier, multiplier, accuracy: 1e-10)
            XCTAssertEqual(result.elementMultiplier, 1)
        }
    }

    func testFoodGameIsolationAndUnsupportedEffectsRemainVisible() throws {
        let skills = setup([.init(skillID: 28, level: 4),.init(skillID: 24, level: 4),.init(skillID: 22, level: 4)])
        for game in [Game.iceborne, .wilds] {
            XCTAssertEqual(try DamageSkillEngine.resolve(DamageInput(), game: game, setup: skills).input.attack, 300)
        }
        let result = try DamageSkillEngine.resolve(DamageInput(), game: .sunbreak, setup: skills)
        XCTAssertEqual(result.input.attack, 315)
        XCTAssertTrue(result.notes.contains { $0.contains("团子炮击术") && $0.contains("不计入") })
        XCTAssertTrue(result.notes.contains { $0.contains("团子击晕术") && $0.contains("积蓄") })
    }

    func testLegacySessionPreservedAndMealRoundTripsAndClears() throws {
        var session = PageSession(game: .sunbreak)
        session.section = "damage"; session.damageInput.attack = 387
        session.damageSkills.selections = [.init(id: "Mail of Hellfire", level: 3, state: 1)]
        session.damageSkills.scroll = 1
        let legacyData = try JSONEncoder().encode(session)
        let restored = try JSONDecoder().decode(PageSession.self, from: legacyData)
        XCTAssertNil(restored.damageSkills.dango)
        XCTAssertEqual(restored.damageInput.attack, 387)
        XCTAssertEqual(restored.damageSkills.scroll, 1)
        XCTAssertEqual(restored.damageSkills.selections, session.damageSkills.selections)
        session.damageSkills.dango = setup([.init(skillID: 28, level: 4), .init(skillID: 14, level: 3, active: false)]).dango
        let store = PageSessionStore(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), game: .sunbreak)
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        try store.save(session)
        var reloaded = try XCTUnwrap(store.load())
        XCTAssertEqual(reloaded.damageSkills.dango, session.damageSkills.dango)
        reloaded.clearCurrentPage()
        XCTAssertNil(reloaded.damageSkills.dango)
    }

    func testInvalidMealCannotSilentlyBuff() throws {
        var meal = DangoMeal(); meal.slots[0] = .init(skillID: 28, level: 4); meal.slots[1] = .init(skillID: 28, level: 3)
        XCTAssertThrowsError(try meal.validate())
        meal.slots[1].skillID = 0; meal.slots[0].level = 5
        XCTAssertThrowsError(try meal.validate())
        meal.slots[0].level = 4; meal.marksmanOutcome = 3
        XCTAssertThrowsError(try meal.validate())
    }
}
