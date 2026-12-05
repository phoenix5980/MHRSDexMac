import XCTest
@testable import DexCore

final class DangoEffectsTests: XCTestCase {
    private var resources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Imported")
    }

    func testEveryDangoDetailHasFourLevelsAndMatchesOriginalIDs() throws {
        let catalog = try Catalog(resourceURL: resources)
        let entries = catalog.all(.dango)
        XCTAssertEqual(entries.count, 56)
        XCTAssertEqual(Set(DangoEffects.all.map(\.id)), Set(entries.map(\.id)))
        for entry in entries {
            let detail = try catalog.detail(entry)
            let effect = try XCTUnwrap(detail.dangoEffect, entry.name)
            XCTAssertEqual(effect.name, entry.name, "Wrong dump-to-Dex ID mapping")
            XCTAssertFalse(detail.description.isEmpty, "Original description must remain available")
            XCTAssertFalse(effect.metrics.isEmpty, entry.name)
            for metric in effect.metrics {
                XCTAssertEqual(metric.values.count, 4, entry.name)
                XCTAssertTrue(metric.values.allSatisfy { !$0.isEmpty }, entry.name)
            }
            XCTAssertTrue(effect.sources.contains(.reference))
            XCTAssertTrue(effect.sources.allSatisfy { $0.url.scheme == "https" })
        }
    }

    func testBoosterAndDefenderRetainLevelDependentDurationAndThreshold() throws {
        let booster = try XCTUnwrap(DangoEffects.effect(for: .init(.dango, 28), game: .sunbreak))
        XCTAssertEqual(booster.metrics.map(\.values), [
            ["+6", "+9", "+12", "+15"], ["+10", "+15", "+20", "+30"],
            ["10 分钟", "10 分钟", "8 分钟", "8 分钟"]
        ])
        let defender = try XCTUnwrap(DangoEffects.effect(for: .init(.dango, 49), game: .sunbreak))
        XCTAssertEqual(defender.metrics[0].values, ["200", "200", "200", "150"])
        XCTAssertEqual(defender.metrics[1].values, ["×0.8", "×0.7", "×0.6", "×0.5"])
        let chanceDefender = try XCTUnwrap(DangoEffects.effect(for: .init(.dango, 12), game: .sunbreak))
        XCTAssertEqual(chanceDefender.metrics[0].values, Array(repeating: "25%", count: 4))
    }

    func testProbabilityTablesAndDerivedExpectations() throws {
        let marksman = try XCTUnwrap(DangoEffects.effect(for: .init(.dango, 14), game: .sunbreak))
        for level in 0..<4 {
            let chance = try number(marksman.metrics[0].values[level], removing: "%") / 100
            let multiplier = try number(marksman.metrics[1].values[level], removing: "×")
            let expected = try number(marksman.metrics[2].values[level], removing: "×")
            XCTAssertEqual(chance * multiplier + (1 - chance), expected, accuracy: 0.00001)
        }
        for (id, lowChance, highChance) in [(4, 0.1, 0.6), (5, 0.2, 0.8)] {
            let carver = try XCTUnwrap(DangoEffects.effect(for: .init(.dango, id), game: .sunbreak))
            for level in 0..<4 {
                let lowWeight = try number(carver.metrics[2].values[level], removing: "%") / 100
                let highWeight = try number(carver.metrics[3].values[level], removing: "%") / 100
                let expected = try number(carver.metrics[1].values[level], removing: "%") / 100
                XCTAssertEqual(lowWeight + highWeight, 1, accuracy: 0.00001)
                XCTAssertEqual(lowWeight * lowChance + highWeight * highChance, expected, accuracy: 0.00001)
            }
        }
        let polisher = try XCTUnwrap(DangoEffects.effect(for: .init(.dango, 1), game: .sunbreak))
        for level in 0..<4 {
            let probability = try polisher.metrics.reduce(0.0) { sum, metric in
                let fraction = metric.values[level].split(separator: "/")
                return sum + (try XCTUnwrap(Double(fraction[0]))) / (try XCTUnwrap(Double(fraction[1])))
            }
            XCTAssertEqual(probability, 1, accuracy: 0.00001)
        }
    }

    func testLanguageAndGameIsolationAndUncertainSources() throws {
        let english = try Catalog(resourceURL: resources, language: 0)
        let booster = try XCTUnwrap(english.entry(.init(.dango, 28)))
        XCTAssertEqual(booster.name, "Dango Booster")
        XCTAssertEqual(try english.detail(booster).dangoEffect?.id, 28)
        XCTAssertNil(DangoEffects.effect(for: .init(.items, 28), game: .sunbreak))
        for game in [Game.iceborne, .wilds] {
            XCTAssertNil(DangoEffects.effect(for: .init(.dango, 28), game: game))
        }
        XCTAssertNil(DangoEffects.effect(for: .init(.dango, 57), game: .sunbreak))
        for id in [9, 18, 24, 34, 51] {
            XCTAssertFalse(try XCTUnwrap(DangoEffects.effect(for: .init(.dango, id), game: .sunbreak)).caveats.isEmpty)
        }
    }

    private func number(_ text: String, removing prefix: String) throws -> Double {
        try XCTUnwrap(Double(text.replacingOccurrences(of: prefix, with: "")))
    }
}
