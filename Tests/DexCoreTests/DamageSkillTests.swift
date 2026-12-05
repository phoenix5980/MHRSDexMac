import XCTest
@testable import DexCore

final class DamageSkillTests: XCTestCase {
    func testObservedSpiralSlashUsesMatchingDemonMotionAndDoesNotStackArchdemon() throws {
        let motions = try WeaponMotion.load(resourceURL: resources, game: .sunbreak)
        let normal = try XCTUnwrap(motions.first { $0.id == "sunbreak-4-252" })
        let demon = try XCTUnwrap(normal.dualBladeVariant(mode: 2, in: motions))
        XCTAssertEqual(demon.group, "鬼人化")
        XCTAssertEqual(demon.hits[4].elementMultiplier, 1.4)
        XCTAssertEqual(demon.hits[10].motionValue, 21)
        var base = DamageInput(); base.element = 4; base.elementValue = 64
        base.sharpness = 6; base.physicalHitzone = 45; base.elementHitzone = 25
        var skills = setup([("Weakness Exploit",3,0), ("Element Exploit",3,0), ("Critical Element",3,0), ("Strife",3,2), ("Mail of Hellfire",3,1), ("Ice Attack",5,0), ("Kushala Blessing",4,0), ("Maximum Might",3,1)])
        skills.dualBladeMode = 2; skills.scroll = 1
        skills.powercharm = true; skills.powertalon = true; skills.demondrug = 2; skills.mightSeed = true; skills.demonPowder = true
        let effective = try DamageSkillEngine.resolve(base, game: .sunbreak, setup: skills).input
        XCTAssertEqual(effective.attack, 342); XCTAssertEqual(effective.elementValue, 168); XCTAssertEqual(effective.affinity, 100)
        let old = try DamageCalculator.calculateSequence(base, game: .sunbreak, motion: normal, skills: skills)
        let fixed = try DamageCalculator.calculateSequence(base, game: .sunbreak, motion: demon, skills: skills)
        XCTAssertEqual(old.total.expectedTotal, 1111)
        XCTAssertEqual(fixed.total.expectedTotal, 1319)
        var augmentation = WeaponAugmentation(); augmentation.enabled = true; augmentation.expansionLevel = 7
        augmentation.elementLevel = 8; augmentation.attackLevel = 1
        let augmented = try augmentation.resolve(base, hasStatus: false).input
        let full = try DamageCalculator.calculateSequence(augmented, game: .sunbreak, motion: demon, skills: skills)
        XCTAssertEqual(full.total.expectedTotal, 2148)
        var bare = base; bare.elementValue = 100
        var form = DamageSkillSetup(); form.dualBladeMode = 1
        XCTAssertEqual(try DamageSkillEngine.resolve(bare, game: .sunbreak, setup: form).input.elementValue, 120)
        form.dualBladeMode = 2
        XCTAssertEqual(try DamageSkillEngine.resolve(bare, game: .sunbreak, setup: form).input.elementValue, 135)
        form.dualBladeMode = 3
        XCTAssertEqual(try DamageSkillEngine.resolve(bare, game: .sunbreak, setup: form).input.elementValue, 100)
    }
    private var resources: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Imported") }
    private func setup(_ skills: [(String, Int, Int)]) -> DamageSkillSetup {
        var result = DamageSkillSetup()
        result.selections = skills.map { .init(id: $0.0, level: $0.1, state: $0.2) }
        return result
    }

    func testGameSpecificAttackStackingAndInactiveConditions() throws {
        let base = DamageInput()
        var skills = setup([("Attack Boost",5,0), ("Offensive Guard",3,0)])
        for (game, raw, affinity) in [(Game.sunbreak,326.0,0.0), (.iceborne,315,5), (.wilds,321,0)] {
            let resolved = try DamageSkillEngine.resolve(base, game: game, setup: skills).input
            XCTAssertEqual(resolved.attack, raw, accuracy: 1e-8)
            XCTAssertEqual(resolved.affinity, affinity)
        }
        skills.selections[1].state = 1
        for (game, raw) in [(Game.sunbreak,371.0), (.iceborne,360), (.wilds,367.8)] {
            XCTAssertEqual(try DamageSkillEngine.resolve(base, game: game, setup: skills).input.attack, raw, accuracy: 1e-8)
        }
        // Kuro's independently checked example: Wilds raw 250, Attack 5 + Heroics 5 = 347.
        var wilds = base; wilds.attack = 250
        XCTAssertEqual(try DamageSkillEngine.resolve(wilds, game: .wilds, setup: setup([("Attack Boost",5,0),("Heroics",5,1)])).input.attack, 347, accuracy: 1e-8)
        XCTAssertEqual(base.attack, 300, "Repeated recalculation must never mutate/rebuff the weapon base")
    }

    func testSunbreakElementFlatsScrollsAndBloodlustExclusion() throws {
        var base = DamageInput(); base.element = 2; base.elementValue = 100
        var skills = setup([("Water Attack",5,0), ("Strife",3,2), ("Mail of Hellfire",3,1), ("Kushala Blessing",3,0), ("Burst",1,2), ("Blood Awakening",3,2), ("Bloodlust",1,2), ("Critical Element",3,0)])
        skills.dualBladeMode = 2; skills.scroll = 1
        let recovered = try DamageSkillEngine.resolve(base, game: .sunbreak, setup: skills).input
        // 100 × 1.35 × 1.2³ × 1.1 + 4 + 6 + 30 = 296.608 → round at .9, not .5.
        XCTAssertEqual(recovered.elementValue, 296)
        XCTAssertEqual(recovered.attack, 350)
        XCTAssertEqual(recovered.affinity, 40)
        XCTAssertEqual(recovered.criticalElementMultiplier, 1.15, accuracy: 1e-8)
        skills.selections[6].state = 1
        let infected = try DamageSkillEngine.resolve(base, game: .sunbreak, setup: skills).input
        XCTAssertEqual(infected.elementValue, 301); XCTAssertEqual(infected.attack, 360); XCTAssertEqual(infected.affinity, 20)
        skills.selections.append(.init(id: "Dragonheart", level: 5, state: 1))
        XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .sunbreak, setup: skills).input.elementValue, 0)
        let dereliction = setup([("Dereliction",3,3), ("Mail of Hellfire",3,1)])
        let red = try DamageSkillEngine.resolve(base, game: .sunbreak, setup: dereliction).input
        XCTAssertEqual(red.attack, 335); XCTAssertEqual(red.elementValue, 120)
    }

    func testWeaknessUsesEachHitAndWildsOriginalHitzones() throws {
        let motions = try WeaponMotion.load(resourceURL: resources, game: .sunbreak)
        let mixed = try XCTUnwrap(motions.first { $0.unavailable == nil && Set($0.hits.map(\.damageType)).count > 1 })
        var base = DamageInput(); base.weaponType = mixed.weaponType
        let skills = setup([("Weakness Exploit",3,0)])
        let result = try DamageCalculator.calculateSequence(base, game: .sunbreak, motion: mixed, hitzones: [45,44,20], skills: skills)
        for (hit, input) in zip(mixed.hits, result.effectiveInputs) {
            XCTAssertEqual(input.affinity, hit.damageType == 0 ? 50 : 0)
        }
        var wilds = setup([("Weakness Exploit",5,0)])
        wilds.wounded = true; wilds.originalHitzones = [40,45,30]
        base.physicalHitzone = 80
        XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .wilds, setup: wilds, damageType: 0).input.affinity, 0)
        XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .wilds, setup: wilds, damageType: 1).input.affinity, 50)
        var world = skills; world.wounded = true
        XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .iceborne, setup: world).input.affinity, 50)
    }

    func testIceborneUnlockSupersedingSkillsAndElementRounding() throws {
        var base = DamageInput(); base.element = 1; base.elementValue = 300
        var skills = setup([("Non-elemental Boost",1,0)])
        skills.hiddenElement = true
        let locked = try DamageSkillEngine.resolve(base, game: .iceborne, setup: skills).input
        XCTAssertEqual(locked.attack, 315); XCTAssertEqual(locked.elementValue, 0)
        skills.selections.append(.init(id: "Free Elem/Ammo Up", level: 1))
        let unlocked = try DamageSkillEngine.resolve(base, game: .iceborne, setup: skills).input
        XCTAssertEqual(unlocked.attack, 300); XCTAssertEqual(unlocked.elementValue, 100)
        skills.selections.append(.init(id: "Element Acceleration", level: 1, state: 1))
        XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .iceborne, setup: skills).input.elementValue, 360,
                       "Element Acceleration adds two unlock levels to Free Elem 1, then adds 60 element")
        // Unlocking a hidden STATUS must also disable Non-elemental Boost.
        base.element = 0; skills.hasStatus = true
        XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .iceborne, setup: skills).input.attack, 300)
        base.element = 1; base.elementValue = 335
        skills = setup([("Fire Attack",6,0), ("Critical Element",1,0), ("True Critical Element",1,0), ("Dragonvein Awakening",1,1), ("True Dragonvein Awakening",1,1)])
        let resolved = try DamageSkillEngine.resolve(base, game: .iceborne, setup: skills).input
        XCTAssertEqual(resolved.affinity, 40, "True Dragonvein replaces the ordinary effect")
        XCTAssertEqual(resolved.criticalElementMultiplier, 1.55)
        XCTAssertEqual(resolved.elementValue, 652, accuracy: 1e-8)
        // True element 65.2 rounds independently: normal 65, critical 101.
        var exact = resolved; exact.sharpness = 2; exact.elementHitzone = 100
        let damage = try DamageCalculator.calculate(exact, game: .iceborne)
        XCTAssertEqual(damage.normal.element, 49); XCTAssertEqual(damage.critical.element, 76)
        XCTAssertEqual(damage.trueElement, 65)
        base.elementValue = 100
        skills = setup([("Fire Attack",6,0), ("Coalescence",3,1)])
        XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .iceborne, setup: skills).input.elementValue, 250)
    }

    func testWildsWeaponDependentBurstCoalescenceAndCap() throws {
        var base = DamageInput(); base.element = 1; base.elementValue = 400
        let skills = setup([("Fire Attack",3,0), ("Coalescence",3,1), ("Burst",5,2), ("Critical Element",3,0)])
        let duals = try DamageSkillEngine.resolve(base, game: .wilds, setup: skills).input
        XCTAssertEqual(duals.attack, 318); XCTAssertEqual(duals.elementValue, 732, accuracy: 1e-8)
        XCTAssertEqual(duals.criticalElementMultiplier, 1.15, accuracy: 1e-8)
        base.weaponType = 1
        let sword = try DamageSkillEngine.resolve(base, game: .wilds, setup: skills).input
        XCTAssertEqual(sword.elementValue, 884, accuracy: 1e-8)
        XCTAssertEqual(sword.criticalElementMultiplier, 1.21, accuracy: 1e-8)
        base.elementValue = 100
        var capped = skills; capped.selections.append(.init(id: "Elemental Absorption", level: 3, state: 3))
        let cap = try DamageSkillEngine.resolve(base, game: .wilds, setup: capped)
        XCTAssertEqual(cap.input.elementValue, 500); XCTAssertFalse(cap.notes.isEmpty)
        var frenzy = setup([("Antivirus",3,0), ("Gore Magala's Tyranny",2,0)]); frenzy.frenzy = 2
        let recovered = try DamageSkillEngine.resolve(base, game: .wilds, setup: frenzy).input
        XCTAssertEqual(recovered.affinity, 25); XCTAssertEqual(recovered.attack, 315)
        frenzy.frenzy = 1
        let infected = try DamageSkillEngine.resolve(base, game: .wilds, setup: frenzy).input
        XCTAssertEqual(infected.affinity, 0); XCTAssertEqual(infected.attack, 310)
    }

    func testSkillCatalogImportPreservesUnmodelledAndValidatesAllRules() throws {
        for game in Game.allCases {
            let catalog = try Catalog(resourceURL: resources, game: game)
            let definitions = DamageSkillEngine.definitions(for: game)
            XCTAssertEqual(Set(definitions.map(\.id)).count, definitions.count)
            for definition in definitions {
                let skill = try XCTUnwrap(catalog.all(.skills).first { $0.english == definition.id }, "Missing catalog match: \(game) / \(definition.id)")
                XCTAssertEqual(skill.fields.int("MaxLv"), definition.maxLevel, definition.id)
                for state in 0..<max(1, definition.states.count) {
                    let resolved = try DamageSkillEngine.resolve(DamageInput(), game: game, setup: setup([(definition.id, definition.maxLevel, state)]))
                    XCTAssertTrue(try DamageCalculator.calculate(resolved.input, game: game).expectedTotal.isFinite)
                }
            }
            let attack = try XCTUnwrap(catalog.all(.skills).first { $0.english == "Attack Boost" })
            let guardSkill = try XCTUnwrap(catalog.all(.skills).first { $0.english == "Offensive Guard" })
            let defense = try XCTUnwrap(catalog.all(.skills).first { $0.english == "Defense Boost" })
            let imported = DamageSkillEngine.imported([attack.id:99, guardSkill.id:3, defense.id:3], catalog: catalog)
            XCTAssertEqual(imported.count, 3)
            XCTAssertEqual(imported.first { $0.id == "Attack Boost" }?.level, game == .wilds ? 5 : 7)
            XCTAssertEqual(imported.first { $0.id == "Offensive Guard" }?.state, 0)
            XCTAssertNotNil(imported.first { $0.id == "Defense Boost" })
        }
    }

    func testAffinityClampingManualOverrideAndInvalidBase() throws {
        var base = DamageInput(); base.affinity = 90
        var skills = setup([("Critical Eye",7,0), ("Critical Boost",3,0)])
        XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .sunbreak, setup: skills).input.affinity, 100)
        skills.manualCritical = true; base.criticalMultiplier = 1.6
        XCTAssertEqual(try DamageSkillEngine.resolve(base, game: .sunbreak, setup: skills).input.criticalMultiplier, 1.6)
        base.attack = .nan
        XCTAssertThrowsError(try DamageSkillEngine.resolve(base, game: .sunbreak, setup: skills))
    }
}
