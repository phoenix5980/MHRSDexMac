import Foundation

public enum Category: String, CaseIterable, Codable, Identifiable, Sendable {
    case weapons, armor, skills, decorations, monsters, items, quests, locations, charms
    case buddyWeapons, buddyArmor, recipes, melodies, dango, awards, rampageSkills, rampageDecorations, expeditions
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .weapons: return "武器"
        case .armor: return "防具"
        case .skills: return "技能"
        case .decorations: return "装饰珠"
        case .monsters: return "怪物"
        case .items: return "道具与素材"
        case .quests: return "任务"
        case .locations: return "地图"
        case .charms: return "护石图鉴"
        case .buddyWeapons: return "随从武器"
        case .buddyArmor: return "随从防具"
        case .recipes: return "调和"
        case .melodies: return "狩猎笛旋律"
        case .dango: return "团子技能"
        case .awards: return "勋章"
        case .rampageSkills: return "百龙技能"
        case .rampageDecorations: return "百龙装饰珠"
        case .expeditions: return "随从隐秘队"
        }
    }
    public var symbol: String {
        switch self {
        case .weapons: return "hammer"
        case .armor: return "shield"
        case .skills: return "sparkles"
        case .decorations, .rampageDecorations: return "diamond"
        case .monsters: return "pawprint"
        case .items: return "shippingbox"
        case .quests: return "scroll"
        case .locations: return "map"
        case .charms: return "seal"
        case .buddyWeapons, .buddyArmor, .expeditions: return "cat"
        case .recipes: return "flask"
        case .melodies: return "music.note.list"
        case .dango: return "fork.knife"
        case .awards: return "medal"
        case .rampageSkills: return "flame"
        }
    }
    public var prefix: String {
        switch self {
        case .weapons: return "Wpn"
        case .armor: return "Amr"
        case .skills: return "SklTree"
        case .decorations: return "Dco"
        case .monsters: return "Mon"
        case .items: return "Itm"
        case .quests: return "Qst"
        case .locations: return "Loc"
        case .charms: return "Charm"
        case .buddyWeapons: return "PaliWpn"
        case .buddyArmor: return "PaliAmr"
        case .recipes: return "Cbo"
        case .melodies: return "HHSong"
        case .dango: return "KtchSkl"
        case .awards: return "Awd"
        case .rampageSkills: return "RampSkl"
        case .rampageDecorations: return "RampDco"
        case .expeditions: return "PaliTeam"
        }
    }
}

public let weaponTypes = ["全部武器", "大剑", "太刀", "片手剑", "双剑", "大锤", "狩猎笛", "长枪", "铳枪", "斩斧", "盾斧", "操虫棍", "轻弩", "重弩", "弓"]
public let armorParts = ["全部部位", "头部", "胸部", "腕部", "腰部", "脚部"]
public let rankNames = ["全部等级", "下位", "上位", "大师位"]
public let languages = ["English", "简体中文", "繁體中文", "日本語", "한국어", "Deutsch", "Français", "Italiano", "Español"]

public struct EntryRef: Hashable, Codable, Sendable {
    public var category: Category
    public var id: Int
    public init(_ category: Category, _ id: Int) { self.category = category; self.id = id }
    public var key: String { "\(category.rawValue):\(id)" }
}

public struct Entry: Identifiable, Hashable {
    public var reference: EntryRef
    public var fields: Row
    public var id: Int { reference.id }
    public var name: String { fields.text("name") }
    public var english: String { fields.text("english") }
    public var rarity: Int { fields.int("Rare") }
    public var slots: [Int] { [fields.int("Slot1"), fields.int("Slot2"), fields.int("Slot3")].filter { $0 > 0 } }
    public var elementSummary: String {
        if let panels = try? JSONDecoder().decode([String].self, from: Data(fields.text("ElementPanels").utf8)), !panels.isEmpty { return panels.joined(separator: " · ") }
        let labels = ["", "火", "水", "雷", "冰", "龙", "毒", "麻痹", "睡眠", "爆破"]
        var parts: [String] = []
        if fields["ElementValue"] != nil {
            let types = ["", "fire", "water", "thunder", "ice", "dragon", "poison", "paralysis", "sleep", "blast"]
            if let index = types.firstIndex(of: fields.text("Element")), index > 0, fields.double("ElementValue") > 0 {
                parts.append(labels[index] + " " + String(format: "%g", fields.double("ElementValue") * 10) + (fields.int("ElementHidden") == 1 ? "（隐藏）" : ""))
            }
        } else {
            for n in 1...2 {
                let index = fields.int("SpAtk\(n)_ID")
                if index > 0, index < labels.count, fields.double("SpAtk\(n)_Pt") > 0 { parts.append(labels[index] + " " + fields.text("SpAtk\(n)_Pt")) }
            }
        }
        return parts.isEmpty ? "无属性" : parts.joined(separator: " · ")
    }
    public var subtitle: String {
        switch reference.category {
        case .weapons: return "\(weaponTypes[safe: fields.int("Wpn_Type_ID")] ?? "武器") · 攻击 \(fields.int("Atk")) · R\(rarity)\n\(elementSummary)"
        case .armor: return "\(armorParts[safe: fields.int("Part")] ?? "防具") · 防御 \(fields.int("Def")) · R\(rarity)"
        case .decorations: return "\(fields.int("Slot")) 级孔 · \(fields.text("summary"))"
        case .skills: return "最高 Lv.\(fields.int("MaxLv"))"
        case .items: return "R\(rarity) · 携带上限 \(fields.int("Max"))"
        case .quests: return fields.text("summary")
        default: return fields.text("summary").isEmpty ? english : fields.text("summary")
        }
    }
}

public extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

public struct DetailRow: Identifiable {
    public let id = UUID()
    public var cells: [String]
    public var target: EntryRef?
    public init(_ cells: [String], target: EntryRef? = nil) { self.cells = cells; self.target = target }
}
public struct DetailSection: Identifiable {
    public let id = UUID()
    public var title: String
    public var columns: [String]
    public var rows: [DetailRow]
    public var note: String?
    public var sourceURL: URL?
    public init(_ title: String, _ columns: [String], _ rows: [DetailRow], note: String? = nil, sourceURL: URL? = nil) {
        self.title = title; self.columns = columns; self.rows = rows; self.note = note; self.sourceURL = sourceURL
    }
}
public struct EntryDetail {
    public var stats: [(String, String)] = []
    public var sections: [DetailSection] = []
    public var description: String = ""
    public var dangoEffect: DangoEffect?
    public var skillEffect: SkillEffect?
    public var decorationUnlock: DecorationUnlock?
}

public struct Skill: Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var maxLevel: Int
    public init(id: Int, name: String, maxLevel: Int) { self.id = id; self.name = name; self.maxLevel = maxLevel }
}
public struct ArmorPiece: Sendable {
    public var id: Int, part: Int, gender: Int, rank: Int, defense: Int
    public var slots: [Int]
    public var skills: [Int: Int]
    public init(id: Int, part: Int, gender: Int = 3, rank: Int = 3, defense: Int = 0, slots: [Int] = [], skills: [Int: Int] = [:]) {
        self.id = id; self.part = part; self.gender = gender; self.rank = rank; self.defense = defense; self.slots = slots; self.skills = skills
    }
}
public struct Decoration: Sendable {
    public var id: Int, slot: Int
    public var skills: [Int: Int]
    public var allowedOn: String
    public init(id: Int, slot: Int, skills: [Int: Int], allowedOn: String = "any") { self.id = id; self.slot = slot; self.skills = skills; self.allowedOn = allowedOn }
}
public struct Talisman: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var slots: [Int]
    public var skills: [Int: Int]
    public init(id: UUID = UUID(), name: String = "护石", slots: [Int] = [], skills: [Int: Int] = [:]) {
        self.id = id; self.name = name; self.slots = slots.filter { $0 > 0 }.sorted(by: >); self.skills = skills.filter { $0.key > 0 && $0.value > 0 }
    }
    public var fingerprint: String { "\(slots.sorted())|\(skills.keys.sorted().map { "\($0):\(skills[$0]!)" }.joined(separator: ","))" }
}
public struct Loadout: Identifiable, Codable, Sendable {
    public var id = UUID()
    public var name = "我的配装"
    public var weaponID: Int = 0
    public var armorIDs: [Int] = [0, 0, 0, 0, 0]
    public var talismanID: UUID?
    public var decorations: [String: Int] = [:]
    public init() {}
}
public struct SlotPosition: Identifiable, Sendable {
    public var id: String
    public var size: Int
    public var owner: String
}
public struct EquipmentSnapshot: Sendable {
    public var armor: [ArmorPiece]
    public var decorations: [Decoration]
    public var skills: [Skill]
    public var weaponSlots: [Int: [Int]]
    public var weaponSkills: [Int: [Int: Int]] = [:]
    public var armorBonuses: [Int: [EquipmentBonus]] = [:]
    public var separateDecorationKinds = false
    public init(armor: [ArmorPiece], decorations: [Decoration], skills: [Skill], weaponSlots: [Int: [Int]] = [:]) {
        self.armor = armor; self.decorations = decorations; self.skills = skills; self.weaponSlots = weaponSlots
    }
}
