import Foundation

public struct AnomalyMaterialDrop: Decodable, Equatable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case investigation, quest, special
        public var title: String {
            switch self {
            case .investigation: return "怪异讨究"
            case .quest: return "怪异任务"
            case .special: return "特别探究"
            }
        }
    }
    public enum Method: String, Codable, Sendable { case carve, bonus }
    public let itemID: Int
    public let monsterID: Int
    public let kind: Kind
    public let method: Method
    public let minLevel: Int?
    public let maxLevel: Int?
    public let carveChance: Int?
    public let source: String

    public var levelText: String {
        switch kind {
        case .investigation:
            guard let minLevel, let maxLevel else { return "—" }
            return minLevel == maxLevel ? "Lv.\(minLevel)" : "Lv.\(minLevel)–\(maxLevel)"
        case .quest: return "怪异任务（非讨究）"
        case .special: return "特别探究"
        }
    }
    public var methodText: String {
        switch method {
        case .carve: return "剥取／部位破坏" + (carveChance.map { " · 各\($0)%" } ?? "")
        case .bonus: return "任务追加报酬"
        }
    }

    public static func load(resourceURL: URL) throws -> [Self] {
        let data = try Data(contentsOf: resourceURL.appendingPathComponent("sunbreak-anomaly-materials.json"))
        let rows = try JSONDecoder().decode([Self].self, from: data)
        for row in rows {
            guard row.itemID > 0, row.monsterID > 0,
                  URL(string: row.source)?.host == "mhrise.mhrice.info" else { throw DexError("怪异化素材来源数据无效") }
            if row.kind == .investigation {
                guard let lower = row.minLevel, let upper = row.maxLevel, lower >= 1, lower <= upper, upper <= 300 else { throw DexError("怪异讨究等级范围无效") }
            } else if row.minLevel != nil || row.maxLevel != nil { throw DexError("非讨究任务不应带有讨究等级") }
            if row.method == .carve {
                guard let chance = row.carveChance, (1...100).contains(chance) else { throw DexError("怪异化素材剥取概率无效") }
            }
        }
        return rows
    }
}
