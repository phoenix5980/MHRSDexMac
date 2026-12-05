import XCTest
@testable import DexCore

final class AnomalyMaterialTests: XCTestCase {
    private var resources: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Imported") }

    func testAllMaterialsHaveValidLinksAndLevels() throws {
        let drops = try AnomalyMaterialDrop.load(resourceURL: resources)
        let catalog = try Catalog(resourceURL: resources)
        let materials = Set(catalog.all(.items).filter { $0.name.hasPrefix("怪异化的") || $0.name.hasPrefix("破怪的") }.map(\.id))
        XCTAssertEqual(materials.count, 54)
        XCTAssertEqual(Set(drops.map(\.itemID)), materials)
        XCTAssertEqual(Set(drops.map(\.monsterID)).count, 57)
        for drop in drops {
            XCTAssertNotNil(catalog.entry(EntryRef(.items, drop.itemID)))
            XCTAssertNotNil(catalog.entry(EntryRef(.monsters, drop.monsterID)))
            XCTAssertFalse(drop.levelText.isEmpty)
        }
        for id in materials {
            let detail = try catalog.detail(XCTUnwrap(catalog.entry(EntryRef(.items, id))))
            XCTAssertEqual(detail.sections.first?.title, "怪异化素材来源")
            XCTAssertFalse(detail.sections.first?.rows.isEmpty ?? true)
        }
    }

    func testDireHardboneCarvesEndAt160ButBonusContinuesThrough300() throws {
        let rows = try AnomalyMaterialDrop.load(resourceURL: resources).filter { $0.itemID == 2893 }
        XCTAssertEqual(Set(rows.map(\.monsterID)), [72, 74, 81]) // Magma Almudron, Lunagaron, Tigrex
        for monster in [72, 74, 81] {
            let drops = rows.filter { $0.monsterID == monster }
            XCTAssertEqual(drops.count, 3)
            let carve = try XCTUnwrap(drops.first { $0.method == .carve })
            XCTAssertEqual(carve.minLevel, 101); XCTAssertEqual(carve.maxLevel, 160)
            XCTAssertEqual(carve.carveChance, 40)
            let bonus = try XCTUnwrap(drops.first { $0.method == .bonus && $0.kind == .investigation })
            XCTAssertEqual(bonus.minLevel, 101); XCTAssertEqual(bonus.maxLevel, 300)
            XCTAssertNil(bonus.carveChance)
            let special = try XCTUnwrap(drops.first { $0.kind == .special })
            XCTAssertEqual(special.method, .bonus); XCTAssertNil(special.minLevel)
            XCTAssertEqual(special.levelText, "特别探究")
        }
    }

    func testMonsterEntryLevelsAndMaterialTierBoundaries() throws {
        let rows = try AnomalyMaterialDrop.load(resourceURL: resources)
        let direBone = try XCTUnwrap(rows.first { $0.itemID == 2877 && $0.monsterID == 74 && $0.kind == .investigation && $0.method == .carve })
        XCTAssertEqual(direBone.minLevel, 51) // The raw reward table begins at 1; Lunagaron cannot appear there.
        XCTAssertEqual(direBone.maxLevel, 100)
        let bone = try XCTUnwrap(rows.first { $0.itemID == 2584 && $0.monsterID == 39 && $0.kind == .investigation && $0.method == .carve })
        XCTAssertEqual(bone.minLevel, 1); XCTAssertEqual(bone.maxLevel, 30)
        let risen = try XCTUnwrap(rows.first { $0.itemID == 2963 && $0.monsterID == 88 && $0.kind == .investigation && $0.method == .carve })
        XCTAssertEqual(risen.minLevel, 221); XCTAssertEqual(risen.maxLevel, 300)
        let quest = try XCTUnwrap(rows.first { $0.itemID == 2584 && $0.kind == .quest })
        XCTAssertNil(quest.minLevel); XCTAssertNil(quest.maxLevel)
        XCTAssertEqual(quest.levelText, "怪异任务（非讨究）")
    }

    func testDetailLinksWorkBothWaysAndKeepUsesAndOtherGames() throws {
        let catalog = try Catalog(resourceURL: resources)
        let item = try XCTUnwrap(catalog.entry(EntryRef(.items, 2893)))
        let detail = try catalog.detail(item)
        let sources = try XCTUnwrap(detail.sections.first)
        XCTAssertEqual(sources.rows.count, 9)
        XCTAssertEqual(Set(sources.rows.compactMap(\.target)), Set([72, 74, 81].map { EntryRef(.monsters, $0) }))
        XCTAssertTrue(detail.sections.contains { $0.title == "用途 · 装饰珠" })
        let monster = try catalog.detail(XCTUnwrap(catalog.entry(EntryRef(.monsters, 74))))
        XCTAssertTrue(monster.sections.first?.rows.contains { $0.target == item.reference } ?? false)
        let english = try Catalog(resourceURL: resources, language: 0)
        let englishDetail = try english.detail(XCTUnwrap(english.entry(item.reference)))
        XCTAssertTrue(englishDetail.sections.first?.rows.contains { $0.cells.first == "Lunagaron" } ?? false)
        let potion = try XCTUnwrap(catalog.all(.items).first { $0.english == "Potion" })
        XCTAssertFalse(try catalog.detail(potion).sections.contains { $0.title == "怪异化素材来源" })
        for game in [Game.iceborne, .wilds] {
            let other = try Catalog(resourceURL: resources, game: game)
            for entry in other.all(.items) where entry.id == 2893 {
                XCTAssertFalse(try other.detail(entry).sections.contains { $0.title == "怪异化素材来源" })
            }
        }
    }
}
