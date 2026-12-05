import Foundation

public enum MonsterCombatState: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal, enraged, afflicted
    public var id: String { rawValue }
    public var title: String {
        switch self { case .normal: return "普通"; case .enraged: return "愤怒"; case .afflicted: return "怪异凶化" }
    }
    public var isEnraged: Bool { self != .normal }
}

public struct MonsterTargetSelection: Codable, Sendable {
    public var automatic = true
    public var state = MonsterCombatState.normal
    public var formID = ""
    public init() {}
}

public struct MonsterCombatForm: Codable, Identifiable, Sendable {
    public let id: String
    public let key: String
    public let name: String
    public let sourceName: String
    public let state: MonsterCombatState?
    public let zones: [Hitzone]

    public func zone(preferredID: String) -> Hitzone? {
        if let exact = zones.first(where: { $0.id == preferredID }) { return exact }
        // Keep the body part when a form-specific variant disappears.
        let part = preferredID.split(separator: "|").first
        return zones.first { $0.id.split(separator: "|").first == part } ?? zones.first
    }
}

public struct MonsterCombatProfile: Codable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let source: String
    public let eligibilitySource: String
    public let enragedMultiplier: Double
    public let canAfflict: Bool
    public let forms: [MonsterCombatForm]
    public var states: [MonsterCombatState] { canAfflict ? [.normal, .enraged, .afflicted] : [.normal, .enraged] }

    public func forms(for state: MonsterCombatState) -> [MonsterCombatForm] {
        guard states.contains(state) else { return [] }
        let phase: MonsterCombatState = state.isEnraged ? .enraged : .normal
        let available = forms.filter { $0.state == nil || $0.state == phase }
        return available.filter { $0.key == "base" } + available.filter { $0.key != "base" }
    }
    public func form(for state: MonsterCombatState, preferredID: String) -> MonsterCombatForm? {
        let available = forms(for: state)
        if let exact = available.first(where: { $0.id == preferredID }) { return exact }
        if let previous = forms.first(where: { $0.id == preferredID }),
           let same = available.first(where: { $0.key == previous.key }) { return same }
        return available.first
    }
    public func multiplier(for state: MonsterCombatState) throws -> Double {
        guard states.contains(state) else { throw DexError("此怪物没有怪异凶化形态。怪异克服古龙与怪异凶化不同。") }
        return state.isEnraged ? enragedMultiplier : 1
    }
    public static func load(resourceURL: URL) throws -> [MonsterCombatProfile] {
        let data = try Data(contentsOf: resourceURL.appendingPathComponent("sunbreak-monster-states.json"))
        let profiles = try JSONDecoder().decode([Self].self, from: data)
        guard !profiles.isEmpty, Set(profiles.map(\.id)).count == profiles.count else { throw DexError("怪物状态数据重复或为空") }
        for profile in profiles {
            guard profile.enragedMultiplier.isFinite, profile.enragedMultiplier > 0,
                  Set(profile.forms.map(\.id)).count == profile.forms.count,
                  profile.states.allSatisfy({ !profile.forms(for: $0).isEmpty }) else { throw DexError("怪物状态数据无效：\(profile.name)") }
            for form in profile.forms {
                guard !form.zones.isEmpty, Set(form.zones.map(\.id)).count == form.zones.count,
                      form.zones.allSatisfy({ zone in
                          [zone.cut, zone.impact, zone.shot, zone.fire, zone.water, zone.thunder, zone.ice, zone.dragon].allSatisfy { $0.isFinite && (0...200).contains($0) }
                      }) else { throw DexError("部位肉质数据无效：\(profile.name)") }
            }
        }
        return profiles
    }
}
