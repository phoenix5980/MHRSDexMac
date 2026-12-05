import XCTest
@testable import DexCore

final class AnomalyOverviewTests: XCTestCase {
    private var resources: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Imported") }

    func testLevelBoundariesSeparateCarvesFromBonusRewards() throws {
        let catalog = try Catalog(resourceURL: resources)
        var filter = AnomalyOverviewState(); filter.query = "凶硬骨"; filter.useLevel = true
        filter.level = 100
        XCTAssertTrue(catalog.anomalyOverview(filter).isEmpty)
        for level in [101, 160] {
            filter.level = level
            let group = try XCTUnwrap(catalog.anomalyOverview(filter).first)
            XCTAssertEqual(group.id, 2893); XCTAssertEqual(group.monsters.map(\.id), [72,74,81])
            XCTAssertTrue(group.monsters.allSatisfy { $0.availability(.carve) == "Lv.101–160 · 40%" && $0.availability(.bonus) == "Lv.101–300" })
        }
        for level in [161, 300] {
            filter.level = level
            let group = try XCTUnwrap(catalog.anomalyOverview(filter).first)
            XCTAssertTrue(group.monsters.allSatisfy { $0.availability(.carve) == "—" && $0.availability(.bonus) == "Lv.101–300" })
            filter.method = .carve; XCTAssertTrue(catalog.anomalyOverview(filter).isEmpty)
            filter.method = .bonus; XCTAssertEqual(catalog.anomalyOverview(filter).first?.monsters.count, 3)
            filter.method = .all
        }
    }

    func testSearchGroupingTaskTypesAndOtherGames() throws {
        let catalog = try Catalog(resourceURL: resources)
        var filter = AnomalyOverviewState()
        XCTAssertEqual(catalog.anomalyOverview(filter).count, 54)
        filter.query = "LUNAGARON 凶硬骨"
        let group = try XCTUnwrap(catalog.anomalyOverview(filter).first)
        XCTAssertEqual(group.monsters.map(\.id), [74])
        XCTAssertEqual(group.monsters.first?.drops.count, 2) // One row per monster, two acquisition methods.
        filter.kind = .quest
        XCTAssertTrue(catalog.anomalyOverview(filter).isEmpty)
        filter.kind = .special; filter.useLevel = true; filter.level = 1
        let special = try XCTUnwrap(catalog.anomalyOverview(filter).first?.monsters.first)
        XCTAssertEqual(special.availability(.bonus), "特别探究")
        XCTAssertEqual(special.availability(.carve), "—")
        filter.query = "不存在的素材"
        XCTAssertTrue(catalog.anomalyOverview(filter).isEmpty)
        for game in [Game.iceborne, .wilds] {
            XCTAssertTrue(try Catalog(resourceURL: resources, game: game).anomalyOverview(.init()).isEmpty)
        }
    }

    func testPersistResetAndLegacySessionCompatibility() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mhdex-overview-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PageSessionStore(root: root, game: .sunbreak)
        var session = PageSession(game: .sunbreak)
        let legacy = try JSONDecoder().decode(PageSession.self, from: JSONEncoder().encode(session))
        XCTAssertNil(legacy.anomalyOverview)
        session.section = "anomaly"; session.anomalyOverview = AnomalyOverviewState()
        session.anomalyOverview?.query = "冰狼龙"; session.anomalyOverview?.level = 161
        session.anomalyOverview?.useLevel = true; session.anomalyOverview?.method = .bonus
        session.anomalyOverview?.selectedID = 2893
        session.damageInput.attack = 432
        try store.save(session)
        let restored = try XCTUnwrap(store.load())
        XCTAssertEqual(restored.anomalyOverview, session.anomalyOverview)
        XCTAssertEqual(restored.anomalyOverview?.selectedID, 2893)
        let oldFilter = Data(#"{"query":"凶硬骨","kind":"investigation","useLevel":true,"level":161,"method":"bonus"}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(AnomalyOverviewState.self, from: oldFilter).selectedID)
        XCTAssertEqual(restored.section, "anomaly")
        session.anomalyOverview?.level = 301
        XCTAssertThrowsError(try store.save(session))
        session = restored
        let backup = try XCTUnwrap(store.archiveBeforeReset())
        session.clearCurrentPage(); try store.save(session)
        XCTAssertNil(try store.load()?.anomalyOverview)
        XCTAssertEqual(try store.load()?.damageInput.attack, 432)
        XCTAssertEqual(try JSONDecoder().decode(PageSession.self, from: Data(contentsOf: backup)).anomalyOverview, restored.anomalyOverview)
    }
}
