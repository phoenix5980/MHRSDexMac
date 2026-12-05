import XCTest
@testable import DexCore

final class PageSessionTests: XCTestCase {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mhdex-page-tests-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }
    func testReopenRestoresAllFormsResultsAndIndependentCatalogPages() throws {
        let root = try root()
        var session = PageSession(game: .sunbreak)
        session.section = "damage"; session.draft.name = "未保存草稿"
        session.draft.armorIDs = [1,2,3,4,5]; session.draft.decorations = ["head-0": 123]
        session.catalogPages["weapons"] = CatalogPageState()
        session.catalogPages["weapons"]?.query = "冰"; session.catalogPages["weapons"]?.typeFilter = 4
        session.catalogPages["armor"] = CatalogPageState()
        session.catalogPages["armor"]?.rankFilter = 3; session.catalogPages["armor"]?.selectedID = 23
        session.solverRequirements = [1: 7, 8: 3]; session.solverGender = 2
        session.solverTalismanID = UUID(); session.solverMasterOnly = false
        session.searchReport = SearchReport(builds: [session.draft], finish: .limit, nodes: 17, elapsed: 1.23, candidateCounts: [2,3,4,5,6])
        session.damageInput.attack = 317; session.damageInput.element = 4; session.damageInput.elementValue = 64
        session.damageWeaponID = 55; session.damageMonsterID = 9; session.damageZoneID = "头部"
        session.damageMotionID = "sunbreak-4-353"; session.damageDualBladeMode = 2
        session.damageSkills.selections = [.init(id: "Strife", level: 3, state: 2)]
        session.damageSkills.scroll = 1; session.damageSkills.mightSeed = true
        session.weaponAugmentation = WeaponAugmentation(); session.weaponAugmentation?.enabled = true
        session.weaponAugmentation?.expansionLevel = 7; session.weaponAugmentation?.elementLevel = 8
        session.expanded["damage-hits"] = true; session.chooserQueries["damage:motions"] = "螺旋"
        session.talismanForm = TalismanForm(); session.talismanForm?.name = "未保存护石"
        try PageSessionStore(root: root, game: .sunbreak).save(session)
        let reopened = try XCTUnwrap(PageSessionStore(root: root, game: .sunbreak).load())
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(try encoder.encode(reopened), try encoder.encode(session))
        XCTAssertNil(try PageSessionStore(root: root, game: .wilds).load())
        XCTAssertEqual(reopened.searchReport?.builds.first?.name, "未保存草稿")
    }
    func testClearOnlyRequestedPageAndKeepsSavedCollectionsBytes() throws {
        let root = try root()
        let userURL = root.appendingPathComponent("user.json")
        let collections = Data("{\"existing-user-collections\":true}".utf8)
        try collections.write(to: userURL)
        let store = PageSessionStore(root: root, game: .sunbreak)
        var session = PageSession(game: .sunbreak)
        session.section = "damage"; session.damageInput.attack = 999; session.draft.name = "保留工作台"
        session.solverRequirements = [1: 7]
        session.damageSkills.selections = [.init(id: "Strife", level: 3, state: 2)]
        session.weaponAugmentation = WeaponAugmentation(); session.weaponAugmentation?.enabled = true
        try store.save(session)
        let original = try Data(contentsOf: store.url)
        let backup = try XCTUnwrap(store.archiveBeforeReset())
        session.clearCurrentPage(); try store.save(session)
        let reopened = try XCTUnwrap(store.load())
        XCTAssertEqual(reopened.damageInput.attack, 300); XCTAssertTrue(reopened.damageSkills.selections.isEmpty)
        XCTAssertNil(reopened.weaponAugmentation)
        XCTAssertEqual(reopened.draft.name, "保留工作台"); XCTAssertEqual(reopened.solverRequirements, [1: 7])
        XCTAssertEqual(try Data(contentsOf: backup), original)
        XCTAssertEqual(try Data(contentsOf: userURL), collections)
        session.section = "solver"; session.clearCurrentPage()
        XCTAssertTrue(session.solverRequirements.isEmpty); XCTAssertNil(session.searchReport)
    }
    func testCorruptAndWrongGameSessionsArePreservedUntilExplicitReset() throws {
        let root = try root(), store = PageSessionStore(root: root, game: .sunbreak)
        let broken = Data("{incomplete".utf8); try broken.write(to: store.url)
        XCTAssertThrowsError(try store.load())
        XCTAssertEqual(try Data(contentsOf: store.url), broken)
        let archive = try XCTUnwrap(store.archiveBeforeReset())
        try store.save(PageSession(game: .sunbreak))
        XCTAssertEqual(try Data(contentsOf: archive), broken)
        XCTAssertThrowsError(try store.save(PageSession(game: .wilds)))
        var invalid = PageSession(game: .sunbreak); invalid.damageHitzones = []
        XCTAssertThrowsError(try store.save(invalid))
        XCTAssertEqual(try store.load()?.game, .sunbreak)
    }
}
