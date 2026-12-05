import XCTest
@testable import DexCore

final class MultiGameTests: XCTestCase {
    private var resources: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Imported") }

    func testSourceMotionsAndPerHitElementRounding() throws {
        for (game, count) in [(Game.sunbreak, 1208), (.iceborne, 642), (.wilds, 2462)] {
            let motions = try WeaponMotion.load(resourceURL: resources, game: game)
            XCTAssertEqual(motions.count, count)
            XCTAssertEqual(Set(motions.map(\.id)).count, count)
            XCTAssertEqual(Set(motions.map(\.weaponType)), Set(1...14))
            XCTAssertTrue(motions.allSatisfy { !$0.rawMotion.isEmpty && !$0.elementText.isEmpty })
            for motion in motions where motion.unavailable == nil {
                var input = DamageInput(); input.weaponType = motion.weaponType
                var setup = DamageSkillSetup()
                if motion.name == "刚心爆炸" { setup.selections = [.init(id:"Intrepid Heart",level:2)] }
                let result = try DamageCalculator.calculateSequence(input, game: game, motion: motion, hitzones: [60, 45, 30],skills:setup)
                XCTAssertTrue(result.total.expected.total.isFinite)
                XCTAssertEqual(result.hits.count, result.calculatedHits.count)
                if game != .sunbreak { XCTAssertEqual(result.hits.count, motion.hits.count) }
            }
        }
        let motions = try WeaponMotion.load(resourceURL: resources, game: .sunbreak)
        let spiral = try XCTUnwrap(motions.first { $0.weaponType == 4 && $0.name == "鉄蟲糸技「螺旋斬」" && $0.group == "鬼人化" })
        var input = DamageInput(); input.element = 4; input.elementValue = 50; input.affinity = 25
        let result = try DamageCalculator.calculateSequence(input, game: .sunbreak, motion: spiral, hitzones: [60, 45, 30])
        XCTAssertEqual(result.hits.count, 12)
        XCTAssertEqual(result.hits[0].normal.element, 0)
        XCTAssertEqual(result.hits[1].normal.element, 12)
        XCTAssertEqual(result.hits[4].normal.element, 16)
        XCTAssertEqual(result.total.normal.physical, 300)
        XCTAssertEqual(result.total.normal.element, 164)
        XCTAssertEqual(result.total.expected.total, 482.25)
        input.hits = 3
        XCTAssertEqual(try DamageCalculator.calculateSequence(input, game: .sunbreak, motion: spiral).total.expectedTotal, 1446.75)
        XCTAssertTrue(motions.allSatisfy { $0.unavailable == nil })
        input.weaponType = 1
        XCTAssertThrowsError(try DamageCalculator.calculateSequence(input, game: .sunbreak, motion: spiral))
        // Iceborne's old 0.5 elemental note must not overwrite the current 0.6.
        let world = try WeaponMotion.load(resourceURL: resources, game: .iceborne)
        let doubleSlash = try XCTUnwrap(world.first { $0.weaponType == 4 && $0.name == "二段斬り" && $0.group == "通常" })
        XCTAssertEqual(doubleSlash.hits.map(\.elementMultiplier), [0.6, 0.6])
    }

    func testMixedHitzonesAndNonCriticalMotion() throws {
        let motions = try WeaponMotion.load(resourceURL: resources, game: .sunbreak)
        let mixed = try XCTUnwrap(motions.first { $0.unavailable == nil && Set($0.hits.map(\.damageType)).count > 1 })
        var input = DamageInput(); input.weaponType = mixed.weaponType; input.attack = 100; input.sharpness = 2
        let result = try DamageCalculator.calculateSequence(input, game: .sunbreak, motion: mixed, hitzones: [100, 0, 0])
        for (source, hit) in zip(mixed.hits, result.hits) where source.damageType != 0 { XCTAssertEqual(hit.normal.physical, 0) }
        let kunai = try XCTUnwrap(motions.first { $0.name == "鉄蟲糸技「鉄蟲斬糸」追撃" })
        input.weaponType = 4; input.affinity = -100
        let noCrit = try DamageCalculator.calculateSequence(input, game: .sunbreak, motion: kunai)
        XCTAssertEqual(noCrit.total.normal.total, noCrit.total.negative.total)
        XCTAssertEqual(noCrit.total.expected.total, noCrit.total.normal.total)
        XCTAssertTrue(noCrit.effectiveInputs.allSatisfy { $0.affinity == 0 })
    }

    func testWeaponElementPanels() throws {
        for game in Game.allCases {
            let catalog = try Catalog(resourceURL: resources, game: game)
            let fire = try XCTUnwrap(catalog.all(.weapons).first { $0.elementSummary.hasPrefix("火 ") })
            XCTAssertTrue(fire.subtitle.contains(fire.elementSummary))
            XCTAssertNotEqual(fire.elementSummary, "火 0")
        }
        let world = try Catalog(resourceURL: resources, game: .iceborne)
        let hidden = try XCTUnwrap(world.all(.weapons).first { $0.fields.int("ElementHidden") == 1 && $0.fields.double("ElementValue") > 0 })
        XCTAssertTrue(hidden.elementSummary.contains("隐藏"))
        let rise = try Catalog(resourceURL: resources)
        let dual = try XCTUnwrap(rise.all(.weapons).first { $0.fields.int("SpAtk2_ID") > 0 && $0.fields.int("SpAtk2_Pt") > 0 })
        XCTAssertTrue(dual.elementSummary.contains(" · "))
    }

    func testDamageUnitsRoundingAndExpectation() throws {
        var input = DamageInput()
        input.element = 1; input.elementValue = 50; input.affinity = 25; input.criticalElementMultiplier = 1.35
        let rise = try DamageCalculator.calculate(input, game: .sunbreak)
        XCTAssertEqual(rise.normal.total, 60)
        XCTAssertEqual(rise.critical.total, 75)
        XCTAssertEqual(rise.expected.total, 63.75, accuracy: 0.0001)
        // Same effective stats: Iceborne dual blades display 420 raw, 500 element.
        input.attack = 420; input.displayedAttack = true; input.elementValue = 500
        let world = try DamageCalculator.calculate(input, game: .iceborne)
        XCTAssertEqual(world.trueAttack, 300, accuracy: 0.0001)
        XCTAssertEqual(world.expected.total, rise.expected.total, accuracy: 0.0001)
        let wilds = try DamageCalculator.calculate(input, game: .wilds)
        XCTAssertEqual(wilds.normal.total, 59, accuracy: 0.0001)
        XCTAssertEqual(wilds.critical.total, 74.9, accuracy: 0.0001)
        XCTAssertEqual(wilds.expected.total, 62.975, accuracy: 0.0001)
        input.affinity = -25; input.hits = 3
        let negative = try DamageCalculator.calculate(input, game: .iceborne)
        XCTAssertEqual(negative.negative.element, 12)
        XCTAssertEqual(negative.negative.physical, 36)
        XCTAssertEqual(negative.expectedTotal, 171)
    }

    func testDamageRejectsInvalidAndUnsupportedInputs() throws {
        var input = DamageInput(); input.attack = .nan
        XCTAssertThrowsError(try DamageCalculator.calculate(input, game: .sunbreak))
        input.attack = 300; input.physicalHitzone = -1
        XCTAssertThrowsError(try DamageCalculator.calculate(input, game: .iceborne))
        input.physicalHitzone = 60; input.weaponType = 12; input.element = 1; input.elementValue = 50
        XCTAssertThrowsError(try DamageCalculator.calculate(input, game: .wilds))
        input.element = 0
        let ranged = try DamageCalculator.calculate(input, game: .sunbreak)
        XCTAssertEqual(ranged.normal.total, 36, "Ranged physical hits do not use white sharpness")
        input.weaponType = 4; input.sharpness = 6
        XCTAssertThrowsError(try DamageCalculator.calculate(input, game: .wilds))
    }

    func splitEquipment() -> EquipmentSnapshot {
        var equipment = EquipmentSnapshot(armor: (1...5).map { ArmorPiece(id: $0, part: $0, slots: $0 == 1 ? [3] : []) }, decorations: [Decoration(id: 1, slot: 3, skills: [1:1], allowedOn: "weapon"), Decoration(id: 2, slot: 3, skills: [2:1], allowedOn: "armor")], skills: [Skill(id: 1, name: "武器技能", maxLevel: 5), Skill(id: 2, name: "防具技能", maxLevel: 5)], weaponSlots: [9:[3]])
        equipment.separateDecorationKinds = true
        equipment.weaponSkills = [9:[1:1]]
        return equipment
    }

    func testWildsDecorationKindsAndWeaponSkills() {
        let equipment = splitEquipment()
        var build = Loadout(); build.weaponID = 9; build.armorIDs = [1,2,3,4,5]
        build.decorations = ["weapon.0":2, "armor0.0":1]
        XCTAssertEqual(BuildEngine.skills(build, equipment: equipment, talismans: []), [1:1])
        BuildEngine.sanitize(&build, equipment: equipment, talismans: [])
        XCTAssertTrue(build.decorations.isEmpty)
        XCTAssertTrue(BuildEngine.assign([1,2], to: &build, equipment: equipment, talismans: []))
        XCTAssertEqual(build.decorations, ["weapon.0":1, "armor0.0":2])
        XCTAssertEqual(BuildEngine.skills(build, equipment: equipment, talismans: []), [1:2,2:1])
        let before = build.decorations
        XCTAssertFalse(BuildEngine.assign([1,1], to: &build, equipment: equipment, talismans: []))
        XCTAssertEqual(build.decorations, before)
        var options = SearchOptions(requirements: [1:2,2:1]); options.weaponID = 9; options.maxResults = 1
        let report = ArmorSolver(equipment: equipment, options: options).search()
        XCTAssertEqual(report.builds.count, 1)
        for result in report.builds { XCTAssertEqual(BuildEngine.skills(result, equipment: equipment, talismans: []), [1:2,2:1]) }
        options.requirements = [1:3]
        XCTAssertTrue(ArmorSolver(equipment: equipment, options: options).search().builds.isEmpty)
    }

    func testSetBonusesUsePieceThresholdAndHighestRankOnly() {
        var equipment = splitEquipment()
        let ranks = [EquipmentBonus(key: "test-set", pieces: 2, skill: 3, level: 1), EquipmentBonus(key: "test-set", pieces: 4, skill: 3, level: 2)]
        equipment.armorBonuses = Dictionary(uniqueKeysWithValues: (1...5).map { ($0, ranks) })
        var build = Loadout(); build.armorIDs = [1,0,0,0,0]
        XCTAssertNil(BuildEngine.skills(build, equipment: equipment, talismans: [])[3])
        build.armorIDs = [1,2,0,0,0]
        XCTAssertEqual(BuildEngine.skills(build, equipment: equipment, talismans: [])[3], 1)
        build.armorIDs = [1,2,3,4,5]
        XCTAssertEqual(BuildEngine.skills(build, equipment: equipment, talismans: [])[3], 2)
    }

    func testLegacyProfilesRemainSeparate() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var rise = UserState(); rise.favorites = ["weapons:1"]; rise.talismans = [Talisman(name: "旧护石", skills: [1:2])]; rise.loadouts = [Loadout()]
        let original = try JSONEncoder().encode(rise)
        try original.write(to: directory.appendingPathComponent("user.json"))
        for game in [Game.iceborne, .wilds] {
            var other = UserState(); other.favorites = ["weapons:1"]; other.talismans = [Talisman(name: game.rawValue, skills: [1:1])]
            try JSONEncoder().encode(other).write(to: directory.appendingPathComponent(game.profileName))
        }
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(Game.sunbreak.profileName)), original)
        XCTAssertEqual(Set(Game.allCases.map(\.profileName)).count, 3)
        let restored = try JSONDecoder().decode(UserState.self, from: original)
        XCTAssertEqual(restored.talismans.first?.name, "旧护石")
        XCTAssertEqual(restored.loadouts.count, 1)
    }

    func testImportedCatalogsAndEveryLink() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Imported")
        guard FileManager.default.fileExists(atPath: resources.appendingPathComponent("wilds.sqlite").path) else { throw XCTSkip("Run scripts/import_games.py to verify imported datasets") }
        for game in [Game.iceborne, .wilds] {
            let catalog = try Catalog(resourceURL: resources, game: game)
            XCTAssertEqual(Set(catalog.all(.weapons).map { $0.fields.int("Wpn_Type_ID") }), Set(1...14))
            XCTAssertEqual(catalog.all(.weapons).count, game == .wilds ? 1188 : 3544)
            XCTAssertFalse(catalog.all(.armor).isEmpty)
            XCTAssertFalse(catalog.all(.charms).isEmpty)
            for category in catalog.availableCategories {
                for entry in catalog.all(category) {
                    XCTAssertFalse(entry.name.isEmpty)
                    let detail = try catalog.detail(entry)
                    for section in detail.sections {
                        for row in section.rows { if let target = row.target { XCTAssertNotNil(catalog.entry(target), "Dangling \(game) link: \(target)") } }
                    }
                }
            }
            let rathalos = try XCTUnwrap(catalog.all(.monsters).first { $0.english == "Rathalos" })
            let zones = try catalog.hitzones(rathalos.id)
            XCTAssertFalse(zones.isEmpty)
            XCTAssertEqual(Set(zones.map(\.id)).count, zones.count)
            XCTAssertTrue(zones.allSatisfy { (0...100).contains($0.cut) })
            let firstArmor = try XCTUnwrap(catalog.all(.armor).first)
            XCTAssertNotNil(catalog.imageURL(firstArmor, icon: true))
            XCTAssertTrue(catalog.equipment.armor.allSatisfy { $0.part >= 1 && $0.part <= 5 })
        }
    }
}
