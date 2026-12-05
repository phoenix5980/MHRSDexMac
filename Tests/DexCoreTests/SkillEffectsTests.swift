import XCTest
@testable import DexCore

final class SkillEffectsTests: XCTestCase {
    private var resources: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Imported") }

    func testAll147CatalogSkillsHaveEveryLevelIncludingMissingOriginalLevel() throws {
        let catalog = try Catalog(resourceURL: resources)
        XCTAssertEqual(SkillEffects.all.count, 147)
        XCTAssertEqual(SkillEffects.all.reduce(0) { $0 + $1.levels.count }, 459)
        XCTAssertEqual(Set(SkillEffects.all.map(\.id)), Set(catalog.all(.skills).map(\.id)))
        for entry in catalog.all(.skills) {
            let effect = try XCTUnwrap(try catalog.detail(entry).skillEffect, entry.name)
            XCTAssertEqual(effect.name, entry.name)
            XCTAssertEqual(effect.english, entry.english)
            XCTAssertEqual(effect.levels.count, entry.fields.int("MaxLv"))
            XCTAssertTrue(effect.levels.allSatisfy { !$0.isEmpty && !$0.contains("<lf>") })
            XCTAssertFalse(try catalog.detail(entry).sections.contains { $0.title == "等级效果" }, "Avoid showing stale vague levels beside numerical levels")
        }
        XCTAssertNotNil(SkillEffects.effect(english: "Steadiness", game: .sunbreak)?.level(3))
    }

    func testMailOfHellfireAllScrollCostsAndBonusesAreExplicit() throws {
        let effect = try XCTUnwrap(SkillEffects.effect(for: .init(.skills,115), game: .sunbreak))
        XCTAssertEqual(effect.levels, [
            "朱书：攻击 +15，防御 −50；苍书：属性 ×1.05，全属性耐性 −10",
            "朱书：攻击 +25，防御 −75；苍书：属性 ×1.1，全属性耐性 −25",
            "朱书：攻击 +35，防御 −100；苍书：属性 ×1.2，全属性耐性 −50"
        ])
        XCTAssertTrue(effect.referenceURL.absoluteString.contains("BB08J2"))
    }

    func testSourcesAndUncertaintyAreNotLostAcrossLanguagesOrGames() throws {
        let english = try Catalog(resourceURL: resources, language: 0)
        let entry = try XCTUnwrap(english.entry(.init(.skills,115)))
        XCTAssertEqual(try english.detail(entry).skillEffect?.english, "Mail of Hellfire")
        for game in [Game.iceborne, .wilds] {
            XCTAssertNil(SkillEffects.effect(for: .init(.skills,115), game: game))
        }
        XCTAssertNil(SkillEffects.effect(for: .init(.armor,115), game: .sunbreak))
        for id in [24,35,60,73,129,137] {
            XCTAssertFalse(try XCTUnwrap(SkillEffects.effect(for: .init(.skills,id), game: .sunbreak)).caveats.isEmpty)
        }
    }
}
