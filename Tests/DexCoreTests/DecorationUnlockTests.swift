import XCTest
@testable import DexCore

final class DecorationUnlockTests: XCTestCase {
    private var resources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Imported")
    }

    func testEveryDecorationHasRequirementsSourcesAndWorkingLinks() throws {
        let catalog = try Catalog(resourceURL: resources)
        let records = try DecorationUnlock.load(resourceURL: resources)
        XCTAssertEqual(catalog.all(.decorations).count, 244)
        XCTAssertEqual(catalog.all(.rampageDecorations).count, 34)
        XCTAssertEqual(records.count, 278)
        for entry in catalog.all(.decorations) + catalog.all(.rampageDecorations) {
            let detail = try catalog.detail(entry)
            let unlock = try XCTUnwrap(detail.decorationUnlock, entry.name)
            XCTAssertEqual(unlock.entry, entry.reference)
            XCTAssertFalse(unlock.requirements.isEmpty)
            XCTAssertTrue(unlock.sources.contains { $0.url.host == "forum.gamer.com.tw" })
            XCTAssertTrue(unlock.sources.contains { $0.url.host == "mhrise.mhrice.info" })
            for requirement in unlock.requirements {
                if let target = requirement.target { XCTAssertNotNil(catalog.entry(target), entry.name) }
            }
            XCTAssertTrue(detail.sections.contains { $0.title == "生产素材" }, "Keep existing recipes: \(entry.name)")
        }
    }

    func testAnomalyUnlockUsesOnlyKeyMaterialAndKeepsTaskLevelsDistinct() throws {
        let records = try DecorationUnlock.load(resourceURL: resources)
        let attack = try XCTUnwrap(records[EntryRef(.decorations, 167)])
        XCTAssertEqual(attack.requirements.count, 1) // Other recipe ingredients do not unlock it.
        XCTAssertEqual(attack.requirements[0].kind, .material)
        XCTAssertEqual(attack.requirements[0].target, EntryRef(.items, 2966))
        XCTAssertTrue(attack.requirements[0].note?.contains("任务 Lv.241") ?? false)
        let sneak = try XCTUnwrap(records[EntryRef(.decorations, 228)])
        XCTAssertEqual(sneak.requirements[0].target, EntryRef(.items, 2897)) // Dire Fang+, not Dire Wing.
        XCTAssertTrue(sneak.requirements[0].note?.contains("Lv.141") ?? false)
        let bloodening = try XCTUnwrap(records[EntryRef(.rampageDecorations, 29)])
        XCTAssertEqual(bloodening.requirements.count, 1)
        XCTAssertEqual(bloodening.requirements[0].kind, .research)
        XCTAssertTrue(bloodening.requirements[0].text.contains("Lv.111"))
        XCTAssertNil(bloodening.requirements[0].target)
        XCTAssertTrue(bloodening.sources.contains { $0.url.host == "gamewith.jp" })
    }

    func testProgressionMonsterKeysAndMergedForumGroups() throws {
        let records = try DecorationUnlock.load(resourceURL: resources)
        for id in [170, 137] {
            let unlock = try XCTUnwrap(records[EntryRef(.decorations, id)])
            XCTAssertEqual(unlock.requirements[0].text, "解锁大师位 M★2 任务")
            XCTAssertFalse(unlock.notes.isEmpty) // Source discrepancy is visible.
        }
        let grinder = try XCTUnwrap(records[EntryRef(.decorations, 85)])
        let catalog = try Catalog(resourceURL: resources)
        let monster = try XCTUnwrap(grinder.requirements[0].target)
        XCTAssertEqual(catalog.entry(monster)?.english, "Rathian")
        for id in [184, 258, 260] { // All three share one rowspan in the forum.
            let unlock = try XCTUnwrap(records[EntryRef(.decorations, id)])
            XCTAssertEqual(unlock.requirements[0].target, EntryRef(.monsters, 92))
            XCTAssertTrue(unlock.requirements[0].note?.contains("MR10") ?? false)
        }
        let ironwall = try XCTUnwrap(records[EntryRef(.decorations, 35)])
        XCTAssertFalse(ironwall.requirements.isEmpty)
    }

    func testLanguageIndependentIDsAndOtherGamesDoNotInheritSunbreakUnlocks() throws {
        let english = try Catalog(resourceURL: resources, language: 0)
        let entry = try XCTUnwrap(english.entry(EntryRef(.decorations, 167)))
        let unlock = try XCTUnwrap(english.detail(entry).decorationUnlock)
        let target = try XCTUnwrap(unlock.requirements[0].target)
        XCTAssertEqual(english.entry(target)?.name, "Risen Dragon Thickblood")
        XCTAssertNil(try english.detail(XCTUnwrap(english.all(.skills).first)).decorationUnlock)
        for game in [Game.iceborne, .wilds] {
            let other = try Catalog(resourceURL: resources, game: game)
            for decoration in other.all(.decorations) {
                XCTAssertNil(try other.detail(decoration).decorationUnlock)
            }
        }
    }

    func testInvalidResourceIsRejectedInsteadOfSilentlyOmittingConditions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let data = try Data(contentsOf: resources.appendingPathComponent("sunbreak-decoration-unlocks.json"))
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try XCTUnwrap(payload["entries"] as? [[String: Any]])
        func rejects(_ altered: [String: Any]) throws {
            try JSONSerialization.data(withJSONObject: altered).write(to: directory.appendingPathComponent("sunbreak-decoration-unlocks.json"))
            XCTAssertThrowsError(try DecorationUnlock.load(resourceURL: directory))
        }
        try rejects(["schemaVersion": 2, "entries": entries])
        try rejects(["schemaVersion": 1, "entries": [entries[0], entries[0]]])
        var missing = entries[0]; missing["requirements"] = []
        try rejects(["schemaVersion": 1, "entries": [missing]])
        var wrongLink = entries[0]
        wrongLink["requirements"] = [["kind": "material", "text": "取得关键素材", "target": ["category": "monsters", "id": 1]]]
        try rejects(["schemaVersion": 1, "entries": [wrongLink]])
    }
}
