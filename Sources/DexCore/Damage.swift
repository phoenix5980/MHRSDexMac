import Foundation

/// Ordinary physical/elemental hits. Skill mode derives effective stats from a separate
/// immutable base input; manual mode accepts effective stats directly.
public struct DamageInput: Codable, Sendable {
    public var attack = 300.0
    public var displayedAttack = false
    public var weaponType = 4
    public var element = 0
    public var elementValue = 0.0
    public var affinity = 0.0
    public var criticalMultiplier = 1.25
    public var criticalElementMultiplier = 1.0
    public var sharpness = 5
    public var motionValue = 20.0
    public var elementMotion = 1.0
    public var physicalHitzone = 60.0
    public var elementHitzone = 20.0
    public var physicalMultiplier = 1.0
    public var elementMultiplier = 1.0
    public var questMultiplier = 1.0
    public var hits = 1
    /// Iceborne rounds true elemental attack separately for each critical branch.
    public var roundElementBeforeHitzone = false
    /// Optional per-hit physical proc, evaluated after each branch's rounding.
    public var physicalProcChance: Double?
    public var physicalProcMultiplier: Double?
    public init() {}
}

public struct DamageResult: Sendable {
    public struct Hit: Sendable {
        public var physical: Double
        public var element: Double
        public var total: Double { physical + element }
    }
    public var normal: Hit
    public var critical: Hit
    public var negative: Hit
    public var expected: Hit
    public var trueAttack: Double
    public var trueElement: Double
    public var expectedTotal: Double
}

public enum DamageCalculator {
    public static let sharpnessNames = ["红", "橙", "黄", "绿", "蓝", "白", "紫"]
    public static let rawSharpness = [0.5, 0.75, 1, 1.05, 1.2, 1.32, 1.39]
    public static let elementSharpness = [0.25, 0.5, 0.75, 1, 1.0625, 1.15, 1.25]
    public static let elements = ["无属性／异常", "火", "水", "雷", "冰", "龙"]
    public static func displayFactor(game: Game, weaponType: Int) -> Double {
        game == .sunbreak ? 1 : ([1,4.8,3.3,1.4,1.4,5.2,4.2,2.3,2.3,3.5,3.6,3.1,1.3,1.5,1.2][safe: weaponType] ?? 1)
    }
    public static func calculate(_ input: DamageInput, game: Game, allowsElementalAmmo: Bool = false) throws -> DamageResult {
        let values = [input.attack, input.elementValue, input.motionValue, input.elementMotion, input.physicalHitzone, input.elementHitzone, input.physicalMultiplier, input.elementMultiplier, input.questMultiplier, input.criticalMultiplier, input.criticalElementMultiplier]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 100_000 }), input.affinity.isFinite, (-100...100).contains(input.affinity), (1...1000).contains(input.hits), (1...14).contains(input.weaponType), (0...6).contains(input.sharpness), (0...5).contains(input.element), input.physicalHitzone <= 100, input.elementHitzone <= 100 else { throw DexError("请检查输入：数值需有效，肉质为 0–100，会心为 −100%–100%。") }
        guard !(game == .wilds && input.sharpness == 6 && input.weaponType < 12) else { throw DexError("当前荒野快照未确认紫斩，请使用已收录的斩味。") }
        let raw = input.attack / (input.displayedAttack ? displayFactor(game: game, weaponType: input.weaponType) : 1)
        let element = input.element == 0 ? 0 : input.elementValue / (game == .sunbreak ? 1 : 10)
        let melee = input.weaponType < 12
        guard !(input.weaponType == 12 || input.weaponType == 13) || element == 0 || (game == .sunbreak && allowsElementalAmmo) else { throw DexError("请选择属性弹动作以使用对应专用公式，或将自定义动作的属性设为无属性。") }
        let baseRaw = raw * input.motionValue / 100 * input.physicalHitzone / 100 * (melee ? rawSharpness[input.sharpness] : 1) * input.physicalMultiplier * input.questMultiplier
        let elementFactor = input.elementMotion * input.elementHitzone / 100 * (melee ? elementSharpness[input.sharpness] : 1) * input.elementMultiplier * input.questMultiplier
        let precision = game == .wilds ? 10.0 : 1.0
        let procChance = input.physicalProcChance ?? 0
        let procMultiplier = input.physicalProcMultiplier ?? 1
        guard procChance.isFinite, (0...1).contains(procChance), procMultiplier.isFinite,
              (1...10).contains(procMultiplier) else { throw DexError("伤害触发概率或倍率无效。") }
        func hit(_ critical: Double, _ elemental: Double) -> DamageResult.Hit {
            let elementalAttack = input.roundElementBeforeHitzone ? (element * elemental).rounded() : element * elemental
            let ordinary = (baseRaw * critical * precision).rounded() / precision
            let triggered = (baseRaw * critical * procMultiplier * precision).rounded() / precision
            return .init(physical: ordinary * (1 - procChance) + triggered * procChance, element: (elementalAttack * elementFactor * precision).rounded() / precision)
        }
        let normal = hit(1,1), critical = hit(input.criticalMultiplier,input.criticalElementMultiplier), negative = hit(0.75,1)
        let probability = abs(input.affinity) / 100
        let other = input.affinity >= 0 ? critical : negative
        // Expectation is weighted AFTER each branch is rounded, not before.
        let expected = DamageResult.Hit(physical: normal.physical * (1-probability) + other.physical * probability, element: normal.element * (1-probability) + other.element * probability)
        return DamageResult(normal: normal, critical: critical, negative: negative, expected: expected, trueAttack: raw, trueElement: input.roundElementBeforeHitzone ? element.rounded() : element, expectedTotal: expected.total * Double(input.hits))
    }
}
