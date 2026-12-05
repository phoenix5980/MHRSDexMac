import Foundation

public struct CatalogPageState: Codable, Sendable {
    public var selectedID: Int?
    public var query = ""
    public var typeFilter = 0
    public var rarityFilter = 0
    public var rankFilter = 0
    public var favoritesOnly = false
    public init() {}
}

public struct TalismanForm: Codable, Sendable {
    public var existingID: UUID?
    public var name = "护石"
    public var skillA = 1, skillB = -1, levelA = 1, levelB = 0
    public var slotA = 0, slotB = 0, slotC = 0
    public init(existing: Talisman? = nil) {
        guard let existing else { return }
        existingID = existing.id; name = existing.name
        let ids = existing.skills.keys.sorted()
        skillA = ids.first ?? -1; skillB = ids.dropFirst().first ?? -1
        levelA = existing.skills[skillA] ?? 0; levelB = existing.skills[skillB] ?? 0
        slotA = existing.slots[safe: 0] ?? 0; slotB = existing.slots[safe: 1] ?? 0; slotC = existing.slots[safe: 2] ?? 0
    }
}

/// Disposable page state is separate from explicitly saved collections in user.json.
/// Results are snapshots; an interrupted search is never silently restarted on launch.
public struct PageSession: Codable, Sendable {
    public var version = 1
    public var game: Game
    public var section = "weapons"
    public var catalogPages: [String: CatalogPageState] = [:]
    public var draft = Loadout()
    public var solverRequirements: [Int: Int]
    public var solverGender = 1
    public var solverMasterOnly: Bool
    public var solverUseDraftWeapon = true
    public var solverTalismanID: UUID?
    public var searchReport: SearchReport?
    public var damageInput = DamageInput()
    public var damageWeaponID = 0
    public var damageMonsterID = 0
    public var damageZoneID = ""
    public var damageType = 0
    public var damageNote = ""
    public var damageMotionID = ""
    public var damageHitzones = [60.0, 60.0, 60.0]
    public var damageSkills = DamageSkillSetup()
    public var damageDualBladeMode = -1
    public var damageTarget: MonsterTargetSelection?
    public var weaponAugmentation: WeaponAugmentation?
    public var femaleArtwork = false
    public var expanded: [String: Bool] = [:]
    public var chooserQueries: [String: String] = [:]
    public var talismanForm: TalismanForm?
    public var anomalyOverview: AnomalyOverviewState?

    public init(game: Game) {
        self.game = game
        solverRequirements = game == .sunbreak ? [1: 4, 8: 3] : [:]
        solverMasterOnly = game != .wilds
    }
    public mutating func clearCurrentPage() {
        let defaults = PageSession(game: game)
        switch section {
        case "builder": draft = defaults.draft
        case "solver":
            solverRequirements = [:]; solverGender = defaults.solverGender
            solverMasterOnly = defaults.solverMasterOnly; solverUseDraftWeapon = true
            solverTalismanID = nil; searchReport = nil
        case "damage":
            damageInput = defaults.damageInput; damageSkills = defaults.damageSkills
            damageWeaponID = 0; damageMonsterID = 0; damageZoneID = ""; damageType = 0
            damageNote = ""; damageMotionID = ""; damageHitzones = defaults.damageHitzones; damageDualBladeMode = -1
            weaponAugmentation = nil
            damageTarget = nil
            expanded = expanded.filter { !$0.key.hasPrefix("damage-") }
        case "talismans": talismanForm = nil
        case "anomaly": anomalyOverview = nil
        default: catalogPages[section] = nil; femaleArtwork = false
        }
        chooserQueries = chooserQueries.filter { !$0.key.hasPrefix(section + ":") }
    }
    public func validate(for game: Game) throws {
        guard version == 1, self.game == game else { throw DexError("页面记录的版本或游戏不匹配") }
        try damageSkills.dango?.validate()
        try damageSkills.sunbreak?.validate()
        if let overview = anomalyOverview, !(1...300).contains(overview.level) { throw DexError("怪异素材总览的讨究等级无效") }
        guard draft.armorIDs.count == 5, searchReport?.builds.allSatisfy({ $0.armorIDs.count == 5 }) ?? true,
              damageHitzones.count == 3, damageSkills.originalHitzones.count == 3,
              (0...2).contains(damageType), (-1...3).contains(damageDualBladeMode),
              (0...3).contains(damageSkills.dualBladeMode), (1...14).contains(damageInput.weaponType),
              (0...5).contains(damageInput.element), (0...6).contains(damageInput.sharpness) else {
            throw DexError("页面记录包含无效的装备或计算器状态")
        }
    }
}

public struct PageSessionStore {
    public let url: URL
    public let game: Game
    public init(root: URL, game: Game) {
        self.game = game
        url = root.appendingPathComponent("session-\(game.rawValue).json")
    }
    public func load() throws -> PageSession? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let session = try JSONDecoder().decode(PageSession.self, from: Data(contentsOf: url))
        try session.validate(for: game)
        return session
    }
    public func save(_ session: PageSession) throws {
        try session.validate(for: game)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(session)
        if (try? Data(contentsOf: url)) == data { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
    /// Keep a recoverable copy even when the old session cannot be decoded.
    @discardableResult public func archiveBeforeReset() throws -> URL? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let backup = url.deletingLastPathComponent().appendingPathComponent("PageState Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        let target = backup.appendingPathComponent("\(game.rawValue)-\(UUID().uuidString).json")
        try FileManager.default.copyItem(at: url, to: target)
        return target
    }
}
