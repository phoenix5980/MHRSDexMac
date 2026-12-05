import XCTest
@testable import DexCore

final class SunbreakCombatTests: XCTestCase {
    private var resources: URL { URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Imported") }
    private func motion(_ type: Int,_ name: String) throws -> WeaponMotion {
        try XCTUnwrap(WeaponMotion.load(resourceURL:resources,game:.sunbreak).first { $0.weaponType == type && $0.name == name })
    }
    private func base(_ type: Int) -> DamageInput { var i = DamageInput(); i.weaponType = type; return i }
    private func run(_ input: DamageInput,_ name: String,_ setup: DamageSkillSetup = .init()) throws -> DamageSequenceResult {
        try DamageCalculator.calculateSequence(input,game:.sunbreak,motion:motion(input.weaponType,name),hitzones:[60,45,30],skills:setup)
    }
    func testShellingUsesLevelAndIndependentFoodRounding() throws {
        var input = base(8), s = DamageSkillSetup(); s.sunbreak = SunbreakSetup()
        s.sunbreak?.shellingID = 8
        XCTAssertEqual(try run(input,"砲撃",s).total.expected.total,46) // 44 fixed + round(12 * .2)
        input.attack = 999; input.affinity = 100
        XCTAssertEqual(try run(input,"砲撃",s).total.expected.total,46)
        s.selections = [.init(id:"Artillery",level:3)]
        s.dango = DangoMeal(); s.dango?.slots[0] = .init(skillID:24,level:4)
        XCTAssertEqual(try run(input,"砲撃",s).total.expected.total,66.8,accuracy:1e-8) // .8*(63+3)+.2*(66+4)
        let full = try run(input,"フルバースト（全発）",s)
        XCTAssertEqual(full.hits.count,6)
        s.selections.append(.init(id:"Load Shells",level:2))
        XCTAssertEqual(try run(input,"フルバースト（全発）",s).hits.count,7)
        input.sharpness = 0; XCTAssertThrowsError(try run(input,"砲撃",s))
    }
    func testChargeBladeAppendsCorrectPhialsAndDistinguishesElement() throws {
        var input = base(10); input.attack = 140
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup(); s.sunbreak?.shieldCharged = true
        let aed = try run(input,"斧：高出力属性解放斬り",s)
        XCTAssertEqual(aed.hits.count,4)
        XCTAssertEqual(aed.hits.suffix(3).map { $0.normal.physical },[13,13,13]) // author's 140*.07*1.2*1.1 example
        s.selections = [.init(id:"Artillery",level:3)]; s.dango = DangoMeal(); s.dango?.slots[0] = .init(skillID:24,level:2)
        XCTAssertEqual(try run(input,"斧：高出力属性解放斬り",s).hits.last?.normal.physical,19)
        s.sunbreak?.phialType = 5; input.element = 1; input.elementValue = 50
        let element = try run(input,"斧：高出力属性解放斬り",s)
        XCTAssertEqual(element.hits.last?.normal.physical,2)
        XCTAssertEqual(element.hits.last?.normal.element,65)
        XCTAssertEqual(element.hits.last?.critical.total,element.hits.last?.normal.total)
        XCTAssertEqual(try run(input,"斧：超高出力属性解放斬り",s).hits.count,8)
        XCTAssertEqual(try run(input,"斧：超高出力属性解放斬りビンなし",s).hits.count,2)
        s.sunbreak?.phialCount = 0
        XCTAssertEqual(try run(input,"斧：超高出力属性解放斬り",s).hits.count,2)
    }
    func testElementalAmmoUsesOwnElementAndDoesNotRoundItsPanel() throws {
        var input = base(12); input.element = 4; input.elementValue = 999
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup(); s.sunbreak?.elementHitzones = [20,0,0,0,0]
        let result = try run(input,"火炎弾",s)
        XCTAssertEqual(result.total.normal.physical,14); XCTAssertEqual(result.total.normal.element,24)
        s.selections = [.init(id:"Fire Attack",level:5)]
        XCTAssertEqual(try run(input,"火炎弾(属性リロード)",s).total.normal.element,34)
        s.sunbreak?.rapidFire = true
        let rapid = try run(input,"火炎弾",s)
        XCTAssertEqual(rapid.hits.count,3)
        XCTAssertEqual(rapid.hits.first?.normal.element,16) // 52*3*.5*.2 =15.6
    }
    func testStickyExplosionExcludesShotFoodAndKeepsFixedFireSeparate() throws {
        let input = base(12)
        var s = DamageSkillSetup(); s.dango = DangoMeal(); s.dango?.slots[0] = .init(skillID:20,level:4)
        let noFood = try run(input,"LV3徹甲榴弾")
        let temper = try run(input,"LV3徹甲榴弾",s)
        XCTAssertEqual(noFood.hits[1].normal.total,temper.hits[1].normal.total)
        s.selections = [.init(id:"Artillery",level:3),.init(id:"Fire Attack",level:5)]
        let artillery = try run(input,"LV3徹甲榴弾",s)
        XCTAssertEqual(artillery.hits[1].normal.physical,74)
        XCTAssertEqual(artillery.hits[1].normal.element,1)
    }
    func testBowExpandsWeaponArrowsAndChargeBeforeRounding() throws {
        var input = base(14); input.element = 1; input.elementValue = 50
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup(); s.sunbreak?.bowCharges = [1,2,3,5]
        let result = try run(input,"溜4",s)
        XCTAssertEqual(result.hits.count,4)
        XCTAssertEqual(result.total.normal.physical,52) // 300*.11*.3*1.35=13.365 per arrow
        XCTAssertEqual(result.total.normal.element,48)
        s.selections = [.init(id:"Normal/Rapid Up",level:3)]
        XCTAssertEqual(try run(input,"溜4",s).total.normal.physical,64)
        s.sunbreak?.bowCoating = 1
        XCTAssertEqual(try run(input,"溜4",s).total.normal.physical,88)
    }

    func testBowKunaiDoesNotConsumeCoatingDamageOrStatus() throws {
        var input = base(14); input.element = 1; input.elementValue = 50
        let action = try XCTUnwrap(WeaponMotion.load(resourceURL:resources,game:.sunbreak).first { $0.weaponType == 14 && $0.name.contains("一手") })
        func calculate(_ coating: Int) throws -> DamageSequenceResult {
            var setup = DamageSkillSetup(); setup.sunbreak = SunbreakSetup(); setup.sunbreak?.bowCoating = coating
            return try DamageCalculator.calculateSequence(input,game:.sunbreak,motion:action,skills:setup)
        }
        let bare = try calculate(0), power = try calculate(1), poison = try calculate(3)
        XCTAssertEqual(bare.total.normal.total,power.total.normal.total)
        XCTAssertEqual(bare.total.normal.element,poison.total.normal.element)
        XCTAssertEqual(poison.statusBuildup,0)
    }

    func testCatalogAmmoMetadataMatchesSourceMotionNames() throws {
        let catalog = try Catalog(resourceURL:resources,game:.sunbreak)
        let rows = try catalog.database.query("SELECT Wpn_ID FROM DB_Wpn_Ammo WHERE BGShot_4>0 AND LoadQty>0 LIMIT 1")
        let weaponID = try XCTUnwrap(rows.first).int("Wpn_ID")
        let ammo = try catalog.rapidFireAmmo(weaponID:weaponID)
        XCTAssertTrue(ammo.values.contains(true))
        XCTAssertTrue(ammo.keys.allSatisfy { !$0.contains(where: \.isWhitespace) })
        let motions = try WeaponMotion.load(resourceURL:resources,game:.sunbreak)
        XCTAssertTrue(motions.contains { $0.weaponType == 12 && ammo[$0.name] == true })
    }
    func testDragonConversionIncludesMealSkillsCapsAndScroll() throws {
        var input = base(4); input.element = 1; input.elementValue = 50
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup(); s.sunbreak?.resistances = [10,20,-10,40,45]
        s.selections = [.init(id:"Dragon Conversion",level:3,state:1),.init(id:"Furious",level:3),.init(id:"Defense Boost",level:7)]
        XCTAssertEqual(SunbreakCombat.convertedElement(setup:s,weaponType:4),55)
        s.dango = DangoMeal(); s.dango?.slots[0] = .init(skillID:36,level:4)
        XCTAssertEqual(SunbreakCombat.convertedElement(setup:s,weaponType:4),56.25)
        XCTAssertEqual(try DamageSkillEngine.resolve(input,game:.sunbreak,setup:s).input.elementValue,106)
        s.scroll = 1; XCTAssertEqual(SunbreakCombat.convertedElement(setup:s,weaponType:4),0)
        s.scroll = 0; s.selections.append(.init(id:"Dragonheart",level:1,state:1))
        XCTAssertEqual(SunbreakCombat.convertedElement(setup:s,weaponType:4),37.5)
    }
    func testFrostcraftMorphAndChargeMasterOnlyAffectEligibleHits() throws {
        var input = base(9); input.element = 1; input.elementValue = 50
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup(); s.sunbreak?.phialType = 1
        let regular = try run(input,"斧：変形斬り",s)
        s.selections = [.init(id:"Rapid Morph",level:3)]
        let morph = try run(input,"斧：変形斬り",s)
        XCTAssertGreaterThan(morph.total.normal.total,regular.total.normal.total)
        XCTAssertEqual(morph.total.normal.element,regular.total.normal.element)
        s.selections.append(.init(id:"Frostcraft",level:1,state:3))
        XCTAssertEqual(try run(input,"斧：変形斬り",s).effectiveInputs[0].physicalMultiplier,morph.effectiveInputs[0].physicalMultiplier*1.05,accuracy:1e-9)
        input = base(10); input.element = 1; input.elementValue = 50
        s.selections = [.init(id:"Charge Master",level:3)]
        XCTAssertEqual(try run(input,"剣：高圧属性斬り",s).total.normal.element,try run(input,"剣：高圧属性斬り").total.normal.element)
    }
    func testDrawSkillsRequireAnActualDrawOrActiveWindow() throws {
        let input = base(14)
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup()
        s.selections = [.init(id:"Critical Draw",level:3),.init(id:"Punishing Draw",level:3)]
        let regular = try run(input,"溜3",s)
        XCTAssertEqual(regular.effectiveInputs[0].affinity,0)
        XCTAssertEqual(regular.effectiveInputs[0].attack,300)
        s.sunbreak?.drawAttack = true
        let draw = try run(input,"溜3",s)
        XCTAssertEqual(draw.effectiveInputs[0].affinity,60)
        XCTAssertEqual(draw.effectiveInputs[0].attack,307)
        s.sunbreak?.drawAttack = false; s.sunbreak?.drawWindow = true
        XCTAssertEqual(try run(input,"溜3",s).effectiveInputs[0].attack,300)
    }
    func testKinsectIgnoresHunterSkillsAndPowderIsSeparate() throws {
        var input = base(11); input.element = 1; input.elementValue = 50
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup(); s.sunbreak?.kinsectLevel = 15
        let plain = try run(input,"猟虫",s)
        s.selections = [.init(id:"Attack Boost",level:7),.init(id:"Fire Attack",level:5),.init(id:"Frostcraft",level:3,state:3)]
        XCTAssertEqual(try run(input,"猟虫",s).total.normal.total,plain.total.normal.total)
        let dust = try run(input,"粉塵纏（青）",s)
        XCTAssertEqual(dust.total.normal.element,0)
        XCTAssertEqual(dust.total.normal.physical,425) // (300*1.1+10)*1.25
    }
    func testBombAndThrowFoodAreIndependentOfWeaponPanel() throws {
        var input = base(4); input.attack = 999; input.affinity = 100
        var s = DamageSkillSetup(); s.dango = DangoMeal(); s.dango?.slots[0] = .init(skillID:9,level:4)
        s.selections = [.init(id:"Bombardier",level:3)]
        XCTAssertEqual(try run(input,"大桶爆弹",s).total.normal.total,312) // upgraded to 150, not doubled: 150*1.3*1.6
        XCTAssertEqual(try run(input,"大桶爆弹 G",s).total.normal.total,624)
        XCTAssertEqual(try run(input,"小桶爆弹",s).total.normal.total,42)
        s.dango?.slots[0] = .init(skillID:34,level:4)
        XCTAssertEqual(try run(input,"投掷苦无",s).total.normal.total,5)
    }
    func testStatusBoostWeightsRoundedBranchesAndTriggerIsNotRequiredForExhaustPhial() throws {
        let input = base(9)
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup(); s.sunbreak?.phialType = 1
        s.sunbreak?.statusType = 6; s.sunbreak?.statusValue = 30
        s.selections = [.init(id:"Buildup Boost",level:3,state:1)]
        s.sunbreak?.statusProc = 1
        let low = try run(input,"斧：変形斬り",s).total.normal.physical
        s.sunbreak?.statusProc = 2
        let high = try run(input,"斧：変形斬り",s).total.normal.physical
        s.sunbreak?.statusProc = 0
        XCTAssertEqual(try run(input,"斧：変形斬り",s).total.normal.physical,low*2/3+high/3,accuracy:1e-9)
        s.selections.append(.init(id:"Status Trigger",level:1,state:1))
        XCTAssertEqual(try run(input,"斧：変形斬り",s).total.normal.physical,high)
        s.sunbreak?.statusType = 0; s.sunbreak?.statusValue = 0; s.sunbreak?.phialType = 6; s.sunbreak?.phialValue = 30
        s.sunbreak?.statusProc = 1
        let exhaust = try run(input,"斧：変形斬り",s)
        XCTAssertEqual(exhaust.exhaustBuildup,30)
        s.selections = []
        XCTAssertGreaterThan(exhaust.total.normal.physical,try run(input,"斧：変形斬り",s).total.normal.physical)
    }
    func testAmmoAndBowBuildupFoodAndChargeMasterUseIndependentValues() throws {
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup(); s.dango = DangoMeal()
        s.dango?.slots[0] = .init(skillID:10,level:4)
        s.selections = [.init(id:"Poison Attack",level:3)]
        var ammo = base(12); ammo.affinity = 100
        let poison = try run(ammo,"LV1毒弾",s)
        XCTAssertEqual(poison.statusBuildup,58) // 40*1.2+5+5
        XCTAssertEqual(poison.total.normal.total,poison.total.critical.total)
        s.sunbreak?.bowCharges = [1,2,3,5]; s.sunbreak?.bowCoating = 3
        s.selections.append(.init(id:"Charge Master",level:3))
        let bow = try run(base(14),"溜4",s)
        XCTAssertEqual(bow.statusBuildup,4*(4*1.2+5+5)*1.55*1.15,accuracy:1e-9)
        s.sunbreak?.bowCoating = 7; s.sunbreak?.absolutePowerShot = true; s.sunbreak?.boltBoost = true
        s.dango?.slots[1] = .init(skillID:22,level:4)
        let power = try run(base(14),"剛射：溜4",s)
        XCTAssertEqual(power.stunBuildup,4*10*1.2,accuracy:1e-9)
        XCTAssertEqual(power.exhaustBuildup,4*20)
    }
    func testPhialKOAndDangoDoNotApplyToElementPhials() throws {
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup(); s.dango = DangoMeal()
        s.selections = [.init(id:"Slugger",level:3)]
        s.dango?.slots[0] = .init(skillID:22,level:4)
        XCTAssertEqual(try run(base(10),"斧：高出力属性解放斬り",s).stunBuildup,105*1.4*1.2,accuracy:1e-8)
        s.sunbreak?.phialType = 5
        XCTAssertEqual(try run(base(10),"斧：高出力属性解放斬り",s).stunBuildup,0)
    }
    func testLockedBowChargeMalformedStateAndWeaponMetadata() throws {
        var s = DamageSkillSetup(); s.sunbreak = SunbreakSetup(); s.sunbreak?.bowLastChargeLocked = true
        XCTAssertThrowsError(try run(base(14),"溜4",s))
        s.selections = [.init(id:"Bow Charge Plus",level:1)]
        XCTAssertNoThrow(try run(base(14),"溜4",s))
        s.sunbreak?.bowCharges = [-1,-1,-1,-1]
        XCTAssertThrowsError(try run(base(14),"溜4",s))
        let catalog = try Catalog(resourceURL:resources)
        var c = SunbreakSetup(); c.loadWeapon(try XCTUnwrap(catalog.entry(.init(.weapons,161))).fields)
        XCTAssertEqual(c.hiddenPoison,40)
        XCTAssertGreaterThan(try catalog.bowCoatings(weaponID:3615).count,1)
    }
    func test147Skills56DangoAndOldSessionCompatibility() throws {
        XCTAssertEqual(Set(DamageSkillEngine.definitions(for:.sunbreak).map(\.id)),Set(SkillEffects.all.map(\.english)))
        let input = base(8)
        for dango in DangoEffects.all {
            var s = DamageSkillSetup(); s.dango = DangoMeal(); s.dango?.slots[0] = .init(skillID:dango.id,level:4)
            XCTAssertTrue(try run(input,"砲撃",s).total.expected.total.isFinite)
        }
        var session = PageSession(game:.sunbreak)
        XCTAssertNil(try JSONDecoder().decode(PageSession.self,from:JSONEncoder().encode(session)).damageSkills.sunbreak)
        session.damageSkills.sunbreak = SunbreakSetup(); session.damageSkills.sunbreak?.shieldCharged = true
        session.damageSkills.sunbreak?.resistances = [3,4,5,6,7]
        let copy = try JSONDecoder().decode(PageSession.self,from:JSONEncoder().encode(session))
        XCTAssertEqual(copy.damageSkills.sunbreak?.resistances,[3,4,5,6,7]); XCTAssertEqual(copy.damageSkills.sunbreak?.shieldCharged,true)
        session.section = "damage"; session.clearCurrentPage(); XCTAssertNil(session.damageSkills.sunbreak)
    }
}
