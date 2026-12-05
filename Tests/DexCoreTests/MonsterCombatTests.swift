import XCTest
@testable import DexCore

final class MonsterCombatTests: XCTestCase {
    private var resources: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Imported") }
    private func profile(_ name: String) throws -> MonsterCombatProfile {
        try XCTUnwrap(MonsterCombatProfile.load(resourceURL: resources).first { $0.name == name })
    }
    func testAllLargeMonstersAndAfflictedEligibility() throws {
        let profiles = try MonsterCombatProfile.load(resourceURL: resources)
        XCTAssertEqual(profiles.count, 78)
        XCTAssertEqual(profiles.filter(\.canAfflict).count, 52)
        let catalog = try Catalog(resourceURL: resources)
        for profile in profiles {
            XCTAssertNotNil(catalog.entry(EntryRef(.monsters, profile.id)))
            XCTAssertEqual(try profile.multiplier(for: .normal), 1)
            XCTAssertEqual(try profile.multiplier(for: .enraged), profile.enragedMultiplier)
            if profile.canAfflict {
                XCTAssertEqual(try profile.multiplier(for: .afflicted), profile.enragedMultiplier)
                XCTAssertEqual(profile.forms(for: .afflicted).map(\.id), profile.forms(for: .enraged).map(\.id))
            } else { XCTAssertThrowsError(try profile.multiplier(for: .afflicted)); XCTAssertTrue(profile.forms(for: .afflicted).isEmpty) }
        }
        XCTAssertFalse(try profile("怪异克服天彗龙").canAfflict)
        XCTAssertFalse(try profile("霸主・角龙").canAfflict)
    }
    func testEspinasAutomaticallyChangesBothHitzonesAndPreservesPart() throws {
        let espinas = try profile("棘龙")
        let normal = try XCTUnwrap(espinas.form(for: .normal, preferredID: ""))
        let head = try XCTUnwrap(normal.zone(preferredID: ""))
        XCTAssertEqual(head.cut, 30); XCTAssertEqual(head.ice, 15)
        let angry = try XCTUnwrap(espinas.form(for: .enraged, preferredID: normal.id))
        let changed = try XCTUnwrap(angry.zone(preferredID: head.id))
        XCTAssertEqual(changed.cut, 65); XCTAssertEqual(changed.ice, 30)
        let tail = try XCTUnwrap(angry.zones.first { $0.name == "尾巴" })
        let restored = try XCTUnwrap(espinas.form(for: .normal, preferredID: angry.id)?.zone(preferredID: tail.id))
        XCTAssertEqual(restored.name, "尾巴"); XCTAssertEqual(restored.cut, 28)
    }
    func testIndependentFormsAreNotMistakenForAnger() throws {
        let gold = try profile("金火龙")
        let form = try XCTUnwrap(gold.form(for: .enraged, preferredID: ""))
        XCTAssertEqual(form.zone(preferredID: "")?.cut, 22)
        XCTAssertEqual(form.zones.first { $0.name == "头部(劫炎)" }?.cut, 55)
        XCTAssertEqual(form.zones.first { $0.name == "头部(劫炎+破坏后)" }?.cut, 65)
        let rajang = try profile("金狮子")
        let angry = try XCTUnwrap(rajang.form(for: .enraged, preferredID: ""))
        XCTAssertEqual(angry.zones.first { $0.name == "前肢" }?.cut, 45)
        let hardened = try XCTUnwrap(angry.zones.first { $0.name == "前肢(斗气硬化)" })
        XCTAssertEqual(hardened.cut, 10)
        XCTAssertEqual(rajang.form(for: .normal, preferredID: angry.id)?.zone(preferredID: hardened.id)?.name, "前肢")
    }
    func testMatchingIceFormAndReducedEnrageMultiplier() throws {
        let luna = try profile("冰狼龙")
        let ice = try XCTUnwrap(luna.forms(for: .normal).first { $0.name == "冰衣" })
        let angryIce = try XCTUnwrap(luna.form(for: .enraged, preferredID: ice.id))
        XCTAssertEqual(angryIce.name, "冰衣"); XCTAssertEqual(angryIce.state, .enraged)
        XCTAssertEqual(try profile("雷狼龙").multiplier(for: .afflicted), 0.9)
        XCTAssertEqual(try profile("岩龙").multiplier(for: .enraged), 0.8)
        XCTAssertEqual(try profile("角龙").multiplier(for: .afflicted), 1.1)
    }
    func testRageAffectsPhysicalAndElementBeforePerHitRounding() throws {
        var input = DamageInput(); input.attack = 100; input.motionValue = 100
        input.sharpness = 3; input.element = 4; input.elementValue = 100
        input.physicalHitzone = 40; input.elementHitzone = 20
        input.questMultiplier = try profile("角龙").multiplier(for: .afflicted)
        let result = try DamageCalculator.calculate(input, game: .sunbreak)
        XCTAssertEqual(result.normal.physical, 46); XCTAssertEqual(result.normal.element, 22)
        input.questMultiplier = try profile("岩龙").multiplier(for: .enraged)
        let reduced = try DamageCalculator.calculate(input, game: .sunbreak)
        XCTAssertEqual(reduced.normal.physical, 34); XCTAssertEqual(reduced.normal.element, 16)
    }
    func testOldSessionAndHitzonesDecodeWithoutNewKeys() throws {
        var old = PageSession(game: .sunbreak); old.damageInput.questMultiplier = 1.17
        old.damageInput.physicalHitzone = 47; old.damageZoneID = "原有手填部位"
        let data = try JSONEncoder().encode(old)
        let restored = try JSONDecoder().decode(PageSession.self, from: data)
        XCTAssertNil(restored.damageTarget); XCTAssertEqual(restored.damageInput.questMultiplier, 1.17)
        let zone = Hitzone(name: "旧肉质", cut: 30, impact: 40, shot: 20, fire: 0, water: 10, thunder: 5, ice: 15, dragon: 10)
        XCTAssertEqual(try JSONDecoder().decode(Hitzone.self, from: JSONEncoder().encode(zone)).id, "旧肉质")
        old.damageTarget = MonsterTargetSelection(); old.damageTarget?.state = .afflicted; old.damageTarget?.formID = "3"
        let new = try JSONDecoder().decode(PageSession.self, from: JSONEncoder().encode(old))
        XCTAssertEqual(new.damageTarget?.state, .afflicted); XCTAssertEqual(new.damageTarget?.formID, "3")
        old.section = "damage"; old.clearCurrentPage()
        XCTAssertNil(old.damageTarget); XCTAssertEqual(old.damageInput.questMultiplier, 1)
    }
}
