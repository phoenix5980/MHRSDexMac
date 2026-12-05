import Foundation

public enum AnomalyMethodFilter: String, Codable, CaseIterable, Sendable {
    case all, carve, bonus
    public var title: String {
        switch self {
        case .all: return "全部获取方式"
        case .carve: return "剥取／部位破坏"
        case .bonus: return "任务追加报酬"
        }
    }
}

public struct AnomalyOverviewState: Codable, Equatable, Sendable {
    public var query = ""
    public var kind: AnomalyMaterialDrop.Kind = .investigation
    public var useLevel = false
    public var level = 1
    public var method: AnomalyMethodFilter = .all
    public var selectedID: Int?
    public init() {}

    public func includes(_ drop: AnomalyMaterialDrop) -> Bool {
        guard drop.kind == kind, method == .all || method.rawValue == drop.method.rawValue else { return false }
        guard kind == .investigation && useLevel else { return true }
        guard let lower = drop.minLevel, let upper = drop.maxLevel else { return false }
        return (lower...upper).contains(level)
    }
}

public struct AnomalyOverviewMonster: Identifiable {
    public var id: Int { monster.id }
    public let monster: Entry
    public let drops: [AnomalyMaterialDrop]
    public func availability(_ method: AnomalyMaterialDrop.Method) -> String {
        let rows = drops.filter { $0.method == method }
        guard !rows.isEmpty else { return "—" }
        return rows.map { row in row.levelText + (row.carveChance.map { " · \($0)%" } ?? "") }.joined(separator: "\n")
    }
}

public struct AnomalyOverviewMaterial: Identifiable {
    public var id: Int { item.id }
    public let item: Entry
    public let monsters: [AnomalyOverviewMonster]
}
