import Foundation

public struct MotionHit: Codable, Sendable {
    public var motionValue: Double
    public var elementMultiplier: Double
    public var damageType: Int
    public var physicalMultiplier: Double
    public var canCrit: Bool
    /// Sunbreak-specific formula facts; absent in legacy and other-game tables.
    public var formula: String? = nil
    public var fixedElement: Double? = nil
    public var elementType: Int? = nil
    public var rawSharpness: Double? = nil
    public var elementalSharpness: Double? = nil
    public var tags: [String]? = nil
    public var stun: Double? = nil
    public var exhaust: Double? = nil
    public var statusType: Int? = nil
    public var statusValue: Double? = nil
    public var statusMultiplier: Double? = nil
    public var label: String? = nil
}

public struct WeaponMotion: Codable, Identifiable, Sendable {
    public var id: String
    public var weaponType: Int
    public var name: String
    public var aliases: String
    public var group: String
    public var source: URL
    public var rawMotion: String
    public var damageKind: String
    public var elementText: String
    public var notes: String
    public var unavailable: String?
    public var hits: [MotionHit]
    public var displayedMotion: String {
        rawMotion == "0" && hits.contains { $0.formula != nil } ? "按武器配置自动带入" : rawMotion
    }
    public var searchText: String { name + " " + aliases + " " + group }
    public var dualBladeMode: Int? {
        guard weaponType == 4 else { return nil }
        if group.contains("獣") || group.contains("兽") { return 3 }
        if group.contains("鬼人化") { return 2 }
        if group.contains("鬼人強化") || group.contains("鬼人强化") { return 1 }
        return group == "通常" ? 0 : nil
    }
    public func dualBladeVariant(mode: Int, in motions: [WeaponMotion]) -> WeaponMotion? {
        if dualBladeMode == mode { return self }
        // Only substitute the exact same named action in its other form.
        return motions.first { $0.weaponType == 4 && $0.name == name && $0.dualBladeMode == mode }
    }

    public static func load(resourceURL: URL, game: Game) throws -> [WeaponMotion] {
        let data = try Data(contentsOf: resourceURL.appendingPathComponent("\(game.rawValue)-motions.json"))
        return try JSONDecoder().decode([WeaponMotion].self, from: data)
    }
}

public struct DamageSequenceResult: Sendable {
    /// Each hit is rounded independently before addition and affinity weighting.
    public var hits: [DamageResult]
    public var total: DamageResult
    public var effectiveInputs: [DamageInput]
    public var skillNotes: [String]
    public var calculatedHits: [MotionHit] = []
    public var statusBuildup: Double = 0
    public var stunBuildup: Double = 0
    public var exhaustBuildup: Double = 0
}

extension DamageCalculator {
    public static func calculateSequence(_ input: DamageInput, game: Game, motion: WeaponMotion?, hitzones: [Double]? = nil, skills: DamageSkillSetup? = nil, damageType: Int = 0) throws -> DamageSequenceResult {
        if game == .sunbreak, let motion {
            return try SunbreakCombat.calculate(input, motion: motion, hitzones: hitzones, setup: skills ?? DamageSkillSetup())
        }
        if let reason = motion?.unavailable { throw DexError(reason) }
        if let motion {
            guard motion.weaponType == input.weaponType, !motion.hits.isEmpty else { throw DexError("请选择当前武器类型的动作。") }
        }
        let sourceHits = motion?.hits ?? [MotionHit(motionValue: input.motionValue, elementMultiplier: input.elementMotion, damageType: damageType, physicalMultiplier: 1, canCrit: true)]
        var effectiveInputs: [DamageInput] = [], skillNotes: [String] = []
        let results = try sourceHits.map { source -> DamageResult in
            var hit = input
            hit.hits = 1; hit.motionValue = source.motionValue; hit.elementMotion = source.elementMultiplier
            hit.physicalMultiplier *= source.physicalMultiplier
            if motion != nil, let hitzones {
                guard hitzones.count == 3, (0...2).contains(source.damageType) else { throw DexError("请填写斩击、打击与弹的肉质。") }
                hit.physicalHitzone = hitzones[source.damageType]
            }
            if let skills {
                let resolved = try DamageSkillEngine.resolve(hit, game: game, setup: skills, damageType: source.damageType)
                hit = resolved.input
                for note in resolved.notes where !skillNotes.contains(note) { skillNotes.append(note) }
            }
            if !source.canCrit { hit.affinity = 0 }
            effectiveInputs.append(hit)
            var result = try calculate(hit, game: game)
            if !source.canCrit {
                result.critical = result.normal; result.negative = result.normal; result.expected = result.normal; result.expectedTotal = result.normal.total
            }
            return result
        }
        // Validate repeat count even though single-hit calls use hits = 1.
        guard (1...1000).contains(input.hits), let first = results.first else { throw DexError("重复次数需为 1–1000。") }
        func sum(_ key: KeyPath<DamageResult, DamageResult.Hit>) -> DamageResult.Hit {
            .init(physical: results.reduce(0) { $0 + $1[keyPath: key].physical }, element: results.reduce(0) { $0 + $1[keyPath: key].element })
        }
        let expected = sum(\.expected)
        let total = DamageResult(normal: sum(\.normal), critical: sum(\.critical), negative: sum(\.negative), expected: expected,
                                 trueAttack: first.trueAttack, trueElement: first.trueElement, expectedTotal: expected.total * Double(input.hits))
        return DamageSequenceResult(hits: results, total: total, effectiveInputs: effectiveInputs, skillNotes: skillNotes, calculatedHits: sourceHits)
    }
}
