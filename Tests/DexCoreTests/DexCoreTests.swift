import XCTest
@testable import DexCore

final class DexCoreTests: XCTestCase {
    let skills = [Skill(id: 1, name: "攻击", maxLevel: 7), Skill(id: 2, name: "测试技能", maxLevel: 3)]
    func fixture(slots: [Int] = [2,1]) -> EquipmentSnapshot {
        EquipmentSnapshot(armor: (1...5).map { ArmorPiece(id: $0, part: $0, defense: 100, slots: $0 == 1 ? slots : [], skills: $0 == 2 ? [1: 1] : [:]) }, decorations: [Decoration(id: 1, slot: 2, skills: [1: 2]), Decoration(id: 2, slot: 1, skills: [2: 1])], skills: skills)
    }
    func testSearchAssignsDistinctCompatibleSlots() {
        let equipment = fixture()
        var options = SearchOptions(requirements: [1: 3, 2: 1]); options.maxResults = 1
        let report = ArmorSolver(equipment: equipment, options: options).search()
        XCTAssertEqual(report.builds.count, 1)
        let build = report.builds[0]
        XCTAssertEqual(build.decorations.count, 2)
        XCTAssertEqual(BuildEngine.skills(build, equipment: equipment, talismans: []), [1: 3, 2: 1])
        XCTAssertEqual(report.finish, .limit)
    }
    func testSearchRejectsOvercommittedSlot() {
        let report = ArmorSolver(equipment: fixture(slots: [2]), options: SearchOptions(requirements: [1: 3, 2: 1])).search()
        XCTAssertTrue(report.builds.isEmpty)
        XCTAssertEqual(report.finish, .exhausted)
    }
    func testLargeSlotAcceptsSmallJewelAndSanitizeDropsOversized() {
        let equipment = fixture(slots: [4])
        var build = Loadout(); build.armorIDs = [1,2,3,4,5]
        XCTAssertTrue(BuildEngine.assign([1], to: &build, equipment: equipment, talismans: []))
        XCTAssertEqual(BuildEngine.skills(build, equipment: equipment, talismans: [])[1], 3)
        BuildEngine.sanitize(&build, equipment: fixture(slots: [1]), talismans: [])
        XCTAssertTrue(build.decorations.isEmpty)
    }
    func testTalismanSlotsParticipateInSearch() {
        var options = SearchOptions(requirements: [1: 3, 2: 2])
        options.talisman = Talisman(slots: [2,1], skills: [2: 1])
        let report = ArmorSolver(equipment: fixture(slots: []), options: options).search()
        XCTAssertEqual(report.builds.count, 1)
        XCTAssertEqual(report.builds.first?.talismanID, options.talisman?.id)
    }
    func testCancelledSearchReportsCancelledNotNoSolution() {
        let token = SearchCancellation(); token.cancel()
        let report = ArmorSolver(equipment: fixture(), options: SearchOptions(requirements: [1: 3]), cancellation: token).search()
        XCTAssertEqual(report.finish, .cancelled)
    }
    func testDominanceDoesNotTradeHighLevelSlotForLowLevelSlots() {
        var equipment = fixture(slots: [1,1,1])
        equipment.armor.append(ArmorPiece(id: 6, part: 1, defense: 90, slots: [2]))
        let report = ArmorSolver(equipment: equipment, options: SearchOptions(requirements: [1: 3])).search()
        XCTAssertEqual(report.builds.first?.armorIDs.first, 6)
    }
    func testCSVWindowsLineEndingsAndRoundTrip() throws {
        let csv = "1,3,2,0,1,3,-1,0\r\n2,2,1,1,2,2,1,1\r\n"
        let talismans = try TalismanCSV.decode(csv, skills: skills)
        let restored = try TalismanCSV.decode(TalismanCSV.encode(talismans), skills: skills)
        XCTAssertEqual(talismans.map(\.fingerprint), restored.map(\.fingerprint))
    }
    func testCSVRejectsBadSlotUnknownSkillAndPartialLine() {
        for csv in ["1,5,0,0,1,1,-1,0", "1,1,0,0,999,1,-1,0", "1,1,0,0,1,1,-1", "1,1,0,0,1,1,1,2"] { XCTAssertThrowsError(try TalismanCSV.decode(csv, skills: skills)) }
    }
    func testUserDataRoundTrip() throws {
        var state = UserState(); state.favorites = ["weapons:1"]; state.talismans = [Talisman(slots: [4,2], skills: [1: 3])]
        var build = Loadout(); build.armorIDs = [1,2,3,4,5]; build.talismanID = state.talismans[0].id
        state.loadouts = [build]
        let restored = try JSONDecoder().decode(UserState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored.talismans, state.talismans)
        XCTAssertEqual(restored.loadouts.first?.talismanID, state.talismans.first?.id)
    }
    func testRealCatalogDetailsAndResources() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Imported")
        guard FileManager.default.fileExists(atPath: root.path) else { throw XCTSkip("Import the user's data to run integration checks") }
        let catalog = try Catalog(resourceURL: root)
        XCTAssertEqual(catalog.all(.weapons).count, 3925)
        XCTAssertEqual(catalog.all(.armor).count, 1331)
        XCTAssertEqual(catalog.all(.decorations).count, 244)
        XCTAssertEqual(catalog.all(.items).count, 1589)
        XCTAssertEqual(catalog.name(.weapons, 1), "村卫用防卫大剑Ⅰ")
        let expeditions = try catalog.database.query("SELECT Loc_ID,Rank_ID FROM DB_ItmtoPaliTeam GROUP BY Loc_ID,Rank_ID")
        XCTAssertEqual(catalog.all(.expeditions).count, expeditions.count)
        for category in Category.allCases where category != .charms {
            XCTAssertFalse(catalog.all(category).isEmpty, category.rawValue)
            for entry in [catalog.all(category).first, catalog.all(category).last].compactMap({ $0 }) { XCTAssertNoThrow(try catalog.detail(entry), category.rawValue) }
        }
        XCTAssertNotNil(catalog.imageURL(catalog.all(.weapons)[0]))
        XCTAssertNotNil(catalog.imageURL(catalog.all(.monsters)[0]))
        var options = SearchOptions(requirements: [1: 4, 8: 3]); options.maxResults = 2
        let report = ArmorSolver(equipment: catalog.equipment, options: options).search()
        XCTAssertEqual(report.builds.count, 2)
        for build in report.builds {
            let totals = BuildEngine.skills(build, equipment: catalog.equipment, talismans: [])
            XCTAssertGreaterThanOrEqual(totals[1, default: 0], 4); XCTAssertGreaterThanOrEqual(totals[8, default: 0], 3)
        }
    }
}
