import Foundation

public enum BuildEngine {
    public static func accepts(_ jewel: Decoration, at slot: SlotPosition, equipment: EquipmentSnapshot) -> Bool {
        let kind = slot.id.hasPrefix("weapon.") ? "weapon" : "armor"
        return jewel.slot <= slot.size && (!equipment.separateDecorationKinds || jewel.allowedOn == "any" || jewel.allowedOn == kind)
    }
    public static func slots(_ build: Loadout, equipment: EquipmentSnapshot, talismans: [Talisman]) -> [SlotPosition] {
        var result: [SlotPosition] = []
        func add(_ values: [Int], _ prefix: String, _ owner: String) {
            for (i, size) in values.enumerated() where (1...4).contains(size) { result.append(SlotPosition(id: "\(prefix).\(i)", size: size, owner: owner)) }
        }
        add(equipment.weaponSlots[build.weaponID] ?? [], "weapon", "武器")
        for (i, id) in build.armorIDs.prefix(5).enumerated() {
            if let piece = equipment.armor.first(where: { $0.id == id && $0.part == i + 1 }) { add(piece.slots, "armor\(i)", armorParts[i + 1]) }
        }
        if let talisman = talismans.first(where: { $0.id == build.talismanID }) { add(talisman.slots, "talisman", "护石") }
        return result
    }

    public static func skills(_ build: Loadout, equipment: EquipmentSnapshot, talismans: [Talisman]) -> [Int: Int] {
        var total: [Int: Int] = [:]
        func add(_ skills: [Int: Int]) { for (id, level) in skills where id > 0 { total[id, default: 0] += level } }
        add(equipment.weaponSkills[build.weaponID] ?? [:])
        for (i, id) in build.armorIDs.prefix(5).enumerated() {
            if let piece = equipment.armor.first(where: { $0.id == id && $0.part == i + 1 }) { add(piece.skills) }
        }
        if let talisman = talismans.first(where: { $0.id == build.talismanID }) { add(talisman.skills) }
        for position in slots(build, equipment: equipment, talismans: talismans) {
            if let id = build.decorations[position.id], let jewel = equipment.decorations.first(where: { $0.id == id && accepts($0, at: position, equipment: equipment) }) { add(jewel.skills) }
        }
        var counts: [String: Int] = [:], bonuses: [EquipmentBonus] = []
        for (index, id) in build.armorIDs.prefix(5).enumerated() where equipment.armor.contains(where: { $0.id == id && $0.part == index + 1 }) {
            let specs = equipment.armorBonuses[id] ?? []
            for key in Set(specs.map(\.key)) { counts[key, default: 0] += 1 }
            bonuses += specs
        }
        var active: [Int: Int] = [:]
        for b in bonuses where counts[b.key, default: 0] >= b.pieces { active[b.skill] = max(active[b.skill, default: 0], b.level) }
        add(active)
        return total
    }

    public static func sanitize(_ build: inout Loadout, equipment: EquipmentSnapshot, talismans: [Talisman]) {
        let valid = Dictionary(uniqueKeysWithValues: slots(build, equipment: equipment, talismans: talismans).map { ($0.id, $0) })
        build.decorations = build.decorations.filter { key, id in
            guard let position = valid[key], let jewel = equipment.decorations.first(where: { $0.id == id }) else { return false }
            return accepts(jewel, at: position, equipment: equipment)
        }
    }

    public static func assign(_ jewels: [Int], to build: inout Loadout, equipment: EquipmentSnapshot, talismans: [Talisman]) -> Bool {
        var positions = slots(build, equipment: equipment, talismans: talismans).sorted { $0.size < $1.size }
        let pieces = jewels.compactMap { id in equipment.decorations.first { $0.id == id } }.sorted { $0.slot > $1.slot }
        guard pieces.count == jewels.count else { return false }
        var assignments: [String: Int] = [:]
        for jewel in pieces {
            guard let index = positions.firstIndex(where: { accepts(jewel, at: $0, equipment: equipment) }) else { return false }
            assignments[positions.remove(at: index).id] = jewel.id
        }
        build.decorations = assignments
        return true
    }
}

public struct UserState: Codable {
    public var version = 1
    public var favorites: Set<String> = []
    public var talismans: [Talisman] = []
    public var loadouts: [Loadout] = []
    public var language = 1
    public init() {}
}

public enum TalismanCSV {
    public static func decode(_ text: String, skills: [Skill]) throws -> [Talisman] {
        let limits = Dictionary(uniqueKeysWithValues: skills.map { ($0.id, $0.maxLevel) })
        var result: [Talisman] = []
        let lines = text.replacingOccurrences(of: "\u{feff}", with: "").components(separatedBy: .newlines)
        for (index, line) in lines.enumerated() {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            let columns = line.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if index == 0 && columns.first?.lowercased() == "id" { continue }
            guard columns.count == 8, columns.allSatisfy({ Int($0) != nil }) else { throw DexError("第 \(index + 1) 行应包含 8 列整数：编号、三个插槽、技能一编号/等级、技能二编号/等级。") }
            let values = columns.map { Int($0)! }
            guard values[1...3].allSatisfy({ (0...4).contains($0) }) else { throw DexError("第 \(index + 1) 行的插槽必须在 0–4 之间。") }
            var selected: [Int: Int] = [:]
            for i in [4, 6] {
                let id = values[i], level = values[i + 1]
                if id <= 0 && level == 0 { continue }
                guard let maxLevel = limits[id], (1...maxLevel).contains(level), selected[id] == nil else { throw DexError("第 \(index + 1) 行的技能编号、等级或重复技能无效。") }
                selected[id] = level
            }
            result.append(Talisman(name: "护石 \(result.count + 1)", slots: Array(values[1...3]), skills: selected))
        }
        guard !result.isEmpty else { throw DexError("文件中没有有效的护石记录。") }
        return result
    }
    public static func encode(_ talismans: [Talisman]) -> String {
        talismans.enumerated().map { i, talisman in
            let slots = Array((talisman.slots + [0,0,0]).prefix(3))
            let ids = talisman.skills.keys.sorted()
            let a = ids.first ?? -1, b = ids.dropFirst().first ?? -1
            return [i + 1, slots[0], slots[1], slots[2], a, talisman.skills[a] ?? 0, b, talisman.skills[b] ?? 0].map(String.init).joined(separator: ",")
        }.joined(separator: "\r\n") + (talismans.isEmpty ? "" : "\r\n")
    }
}
