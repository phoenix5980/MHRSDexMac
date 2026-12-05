import AppKit
import SwiftUI
import UniformTypeIdentifiers
import DexCore

typealias Category = DexCore.Category

@MainActor final class AppModel: ObservableObject {
    let game: Game
    @Published var catalog: Catalog?
    @Published var error: String?
    @Published var notice: String?
    @Published var state = UserState()
    @Published var session: PageSession { didSet { persistSession() } }
    var section: String { get { session.section } set { session.section = newValue; changeSection() } }
    var selectedID: Int? { get { session.catalogPages[section]?.selectedID } set { session.catalogPages[section, default: .init()].selectedID = newValue } }
    var query: String { get { session.catalogPages[section]?.query ?? "" } set { session.catalogPages[section, default: .init()].query = newValue } }
    var typeFilter: Int { get { session.catalogPages[section]?.typeFilter ?? 0 } set { session.catalogPages[section, default: .init()].typeFilter = newValue } }
    var rarityFilter: Int { get { session.catalogPages[section]?.rarityFilter ?? 0 } set { session.catalogPages[section, default: .init()].rarityFilter = newValue } }
    var rankFilter: Int { get { session.catalogPages[section]?.rankFilter ?? 0 } set { session.catalogPages[section, default: .init()].rankFilter = newValue } }
    var favoritesOnly: Bool { get { session.catalogPages[section]?.favoritesOnly ?? false } set { session.catalogPages[section, default: .init()].favoritesOnly = newValue } }
    var anomalyOverview: AnomalyOverviewState {
        get { session.anomalyOverview ?? AnomalyOverviewState() }
        set { var value = newValue; value.level = min(300, max(1, value.level)); session.anomalyOverview = value }
    }
    var anomalyMaterials: [AnomalyOverviewMaterial] { catalog?.anomalyOverview(anomalyOverview) ?? [] }
    var draft: Loadout { get { session.draft } set { session.draft = newValue } }
    @Published var detail: EntryDetail?
    var solverRequirements: [Int: Int] { get { session.solverRequirements } set { session.solverRequirements = newValue } }
    var solverGender: Int { get { session.solverGender } set { session.solverGender = newValue } }
    var solverMasterOnly: Bool { get { session.solverMasterOnly } set { session.solverMasterOnly = newValue } }
    var solverUseDraftWeapon: Bool { get { session.solverUseDraftWeapon } set { session.solverUseDraftWeapon = newValue } }
    var solverTalismanID: UUID? { get { session.solverTalismanID } set { session.solverTalismanID = newValue } }
    var searchReport: SearchReport? { get { session.searchReport } set { session.searchReport = newValue } }
    @Published var isSearching = false
    var damageInput: DamageInput { get { session.damageInput } set { session.damageInput = newValue } }
    var damageWeaponID: Int { get { session.damageWeaponID } set { session.damageWeaponID = newValue } }
    var damageMonsterID: Int { get { session.damageMonsterID } set { session.damageMonsterID = newValue } }
    var damageZoneID: String { get { session.damageZoneID } set { session.damageZoneID = newValue } }
    @Published var damageZones: [Hitzone] = []
    @Published var monsterProfiles: [MonsterCombatProfile] = []
    @Published var monsterStateError: String?
    var damageMonsterProfile: MonsterCombatProfile? { monsterProfiles.first { $0.id == damageMonsterID } }
    var automaticDamageTarget: Bool {
        get { session.damageTarget?.automatic ?? false }
        set {
            if session.damageTarget == nil { session.damageTarget = MonsterTargetSelection() }
            session.damageTarget?.automatic = newValue
            if newValue { synchronizeDamageTarget() }
        }
    }
    var damageMonsterState: MonsterCombatState {
        get { session.damageTarget?.state ?? .normal }
        set { session.damageTarget?.state = newValue; synchronizeDamageTarget() }
    }
    var damageFormID: String {
        get { session.damageTarget?.formID ?? "" }
        set { session.damageTarget?.formID = newValue; synchronizeDamageTarget() }
    }
    var damageForms: [MonsterCombatForm] { damageMonsterProfile?.forms(for: damageMonsterState) ?? [] }
    var damageType: Int { get { session.damageType } set { session.damageType = newValue } }
    var damageNote: String { get { session.damageNote } set { session.damageNote = newValue } }
    var damageMotionID: String { get { session.damageMotionID } set { session.damageMotionID = newValue } }
    var damageHitzones: [Double] { get { session.damageHitzones } set { session.damageHitzones = newValue } }
    var damageSkills: DamageSkillSetup { get { session.damageSkills } set { session.damageSkills = newValue } }
    var sunbreakCombat: SunbreakSetup {
        get { damageSkills.sunbreak ?? SunbreakSetup() }
        set { damageSkills.sunbreak = newValue }
    }
    var damageDualBladeMode: Int { get { session.damageDualBladeMode } set { session.damageDualBladeMode = newValue; synchronizeDualBladeMotion() } }
    var weaponAugmentation: WeaponAugmentation { get { session.weaponAugmentation ?? WeaponAugmentation() } set { session.weaponAugmentation = newValue } }
    func augmentedWeapon() throws -> AugmentedWeapon {
        guard game == .sunbreak else { return AugmentedWeapon(input: damageInput) }
        if weaponAugmentation.enabled, let weapon = catalog?.entry(EntryRef(.weapons, damageWeaponID)) {
            guard weapon.rarity == 10 else { throw DexError("怪异炼化适用于可炼化的 R10 武器，请先选择对应的最终强化武器。") }
            if weaponAugmentation.rampageLevel > 0 && weapon.fields.int("SlotR") + weaponAugmentation.rampageLevel > 3 {
                throw DexError("百龙孔最高为 3 级，请降低百龙孔扩张等级。")
            }
        }
        return try weaponAugmentation.resolve(damageInput, hasStatus: damageSkills.hasStatus)
    }
    @Published var motions: [WeaponMotion] = []
    @Published var motionError: String?
    var damageMotion: WeaponMotion? { motions.first { $0.id == damageMotionID && $0.weaponType == damageInput.weaponType } }
    var weaponMotions: [WeaponMotion] { motions.filter { $0.weaponType == damageInput.weaponType } }
    var damageSkillDefinitions: [DamageSkillDefinition] { DamageSkillEngine.definitions(for: game) }
    var resolvedDamageSkills: DamageSkillSetup {
        var setup = damageSkills
        if automaticDamageTarget, damageMonsterProfile != nil,
           let index = setup.selections.firstIndex(where: { $0.id == "Agitator" }) {
            setup.selections[index].state = damageMonsterState.isEnraged ? 1 : 0
        }
        if game == .sunbreak && damageInput.weaponType == 4 {
            if damageDualBladeMode >= 0 { setup.dualBladeMode = damageDualBladeMode }
            else {
                setup.dualBladeMode = damageMotion?.dualBladeMode ?? 0
            }
        }
        if game == .sunbreak {
            var combat = sunbreakCombat
            if let weapon = catalog?.entry(EntryRef(.weapons,damageWeaponID)), weapon.fields.int("Wpn_Type_ID") == damageInput.weaponType {
                combat.loadWeapon(weapon.fields)
                if damageInput.weaponType == 14 { combat.bowCoatings = try? catalog?.bowCoatings(weaponID:damageWeaponID) }
                if weaponAugmentation.enabled {
                    combat.shellingID = ((combat.shellingID-1)/8)*8 + min(8,(combat.shellingID-1)%8+1+weaponAugmentation.shellingLevel)
                    combat.statusValue += Double((try? augmentedWeapon().statusBonus) ?? 0)
                }
                if damageInput.weaponType == 12, let name = damageMotion?.name,
                   let ammo = try? catalog?.rapidFireAmmo(weaponID:damageWeaponID) {
                    let key = (name.components(separatedBy:"(").first ?? name).filter { !$0.isWhitespace }
                    combat.rapidFire = ammo[key] ?? false
                }
            }
            combat.elementHitzones = automaticDamageTarget ? damageZones.first(where: { $0.id == damageZoneID }).map { zone in (1...5).map { zone.element($0) } } : nil
            setup.sunbreak = combat
        }
        return setup
    }
    func addDamageSkill(_ definition: DamageSkillDefinition) {
        guard !damageSkills.selections.contains(where: { $0.id == definition.id }) else { return }
        let name = catalog?.all(.skills).first { $0.english == definition.id }?.name ?? definition.name
        damageSkills.selections.append(.init(id: definition.id, name: name, level: 1, state: definition.conditional ? 1 : 0))
    }
    func importDamageBuild() {
        guard let catalog else { return }
        if let weapon = catalog.entry(EntryRef(.weapons, draft.weaponID)) { useDamageWeapon(weapon) }
        let levels = BuildEngine.skills(draft, equipment: catalog.equipment, talismans: state.talismans)
        damageSkills.selections = DamageSkillEngine.imported(levels, catalog: catalog)
        damageSkills.manualCritical = false
        if game == .sunbreak {
            var combat = sunbreakCombat; combat.resistances = Array(repeating:0,count:5)
            var innate: [String:Int] = [:]
            for id in draft.armorIDs {
                if let piece = catalog.entry(EntryRef(.armor,id)) {
                    for (index,key) in ["Res_Fire","Res_Water","Res_Thunder","Res_Ice","Res_Dragon"].enumerated() { combat.resistances[index] += piece.fields.double(key) }
                }
                if let armor = catalog.equipment.armor.first(where: { $0.id == id }) {
                    for (id,level) in armor.skills { if let name = catalog.entry(EntryRef(.skills,id))?.english { innate[name,default:0] += level } }
                }
            }
            combat.armorSkillLevels = innate; sunbreakCombat = combat
        }
        notice = "已载入工作台武器及 \(damageSkills.selections.count) 项技能；请选择条件技能的当前状态。"
    }
    var cancellation: SearchCancellation?
    private var task: Task<Void, Never>?
    private var writable = true
    private var sessionReady = false
    private var sessionWritable = true
    private let sessionStore: PageSessionStore
    private let profileURL: URL
    let resourceURL: URL

    static func dataURL() -> URL {
        if let path = ProcessInfo.processInfo.environment["MHRS_DEX_DATA"] { return URL(fileURLWithPath: path) }
        if let resource = Bundle.main.resourceURL?.appendingPathComponent("Data"), FileManager.default.fileExists(atPath: resource.appendingPathComponent("mhrs.sqlite").path) { return resource }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/Imported")
    }
    static func profileRoot() -> URL {
        if let i = CommandLine.arguments.firstIndex(of: "--profile"), CommandLine.arguments.indices.contains(i + 1) {
            return URL(fileURLWithPath: CommandLine.arguments[i + 1])
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MHRS Dex Mac")
    }
    init(game: Game = .sunbreak) {
        self.game = game
        session = PageSession(game: game)
        sessionStore = PageSessionStore(root: Self.profileRoot(), game: game)
        resourceURL = Self.dataURL()
        profileURL = Self.profileRoot().appendingPathComponent(game.profileName)
        if FileManager.default.fileExists(atPath: profileURL.path) {
            do { state = try JSONDecoder().decode(UserState.self, from: Data(contentsOf: profileURL)) }
            catch { writable = false; self.error = "个人数据无法读取，原文件已保留。本次不覆盖保存：\(error.localizedDescription)" }
        }
        do {
            if let restored = try sessionStore.load() { session = restored }
            else { session.draft = state.loadouts.first ?? Loadout() }
        } catch {
            sessionWritable = false
            self.error = "页面记录无法读取，原文件已保留；本次不覆盖。可用清空按钮备份后重置：\(error.localizedDescription)"
        }
        reload()
        do { motions = try WeaponMotion.load(resourceURL: resourceURL, game: game) }
        catch { motionError = "动作数据未能载入：\(error.localizedDescription)" }
        damageZones = damageMonsterID > 0 ? (try? catalog?.hitzones(damageMonsterID)) ?? [] : []
        if game == .sunbreak {
            do { monsterProfiles = try MonsterCombatProfile.load(resourceURL: resourceURL) }
            catch { monsterStateError = "怪物状态数据未能载入：\(error.localizedDescription)" }
            if session.damageTarget != nil { synchronizeDamageTarget() }
        }
        synchronizeDualBladeMotion()
        if let id = solverTalismanID, !state.talismans.contains(where: { $0.id == id }) { solverTalismanID = nil }
        if category == nil && !["builder", "solver", "talismans", "damage", "favorites", "anomaly"].contains(section) { section = "weapons" }
        if section == "anomaly" && game != .sunbreak { section = "items" }
        changeSection()
        sessionReady = true
        persistSession()
    }
    var category: Category? { Category(rawValue: section) }
    var selected: Entry? { guard let category, let selectedID else { return nil }; return catalog?.entry(EntryRef(category, selectedID)) }
    var filteredEntries: [Entry] {
        guard let category, let catalog else { return [] }
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace).map(String.init)
        return catalog.all(category).filter { entry in
            if favoritesOnly && !state.favorites.contains(entry.reference.key) { return false }
            if rarityFilter > 0 && entry.rarity != rarityFilter { return false }
            if rankFilter > 0 && entry.fields.int("Rank") != rankFilter { return false }
            if typeFilter > 0 {
                if category == .weapons && entry.fields.int("Wpn_Type_ID") != typeFilter { return false }
                if category == .armor && entry.fields.int("Part") != typeFilter { return false }
            }
            let text = entry.name + " " + entry.english + " " + entry.subtitle + " #\(entry.id)"
            return words.allSatisfy { text.localizedCaseInsensitiveContains($0) }
        }
    }
    func changeSection() {
        if category != nil && !filteredEntries.contains(where: { $0.id == selectedID }) { selectedID = filteredEntries.first?.id }
        loadDetail()
    }
    func reload() {
        do {
            catalog = try Catalog(resourceURL: resourceURL, language: state.language, game: game)
            if selectedID == nil { selectedID = category.flatMap { catalog?.all($0).first?.id } }
            loadDetail()
        } catch { self.error = error.localizedDescription }
    }
    func loadDetail() {
        guard let selected else { detail = nil; return }
        do { detail = try catalog?.detail(selected) } catch { detail = nil; self.error = error.localizedDescription }
    }
    func navigate(_ reference: EntryRef) {
        section = reference.category.rawValue
        query = ""; typeFilter = 0; rarityFilter = 0; rankFilter = 0; favoritesOnly = false
        selectedID = reference.id; loadDetail()
    }
    func toggleFavorite(_ reference: EntryRef) {
        if state.favorites.contains(reference.key) { state.favorites.remove(reference.key) } else { state.favorites.insert(reference.key) }
        persist()
    }
    func setLanguage(_ language: Int) { state.language = language; reload(); persist() }
    func persist() {
        guard writable else { error = "个人数据读取失败，原文件未被覆盖。请先备份并检查个人数据目录。"; return }
        do {
            try FileManager.default.createDirectory(at: profileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(state).write(to: profileURL, options: .atomic)
        } catch { self.error = "保存失败：\(error.localizedDescription)" }
    }
    func equip(_ entry: Entry) {
        if entry.reference.category == .charms {
            let skills = (try? JSONDecoder().decode([Int:Int].self, from: Data(entry.fields.text("Skills").utf8))) ?? [:]
            let talisman = Talisman(name: entry.name, skills: skills)
            let existing = state.talismans.first { $0.fingerprint == talisman.fingerprint }
            if existing == nil { state.talismans.append(talisman); persist() }
            draft.talismanID = existing?.id ?? talisman.id
        }
        if entry.reference.category == .weapons { draft.weaponID = entry.id }
        if entry.reference.category == .armor, (1...5).contains(entry.fields.int("Part")) { draft.armorIDs[entry.fields.int("Part") - 1] = entry.id }
        sanitizeDraft(); section = "builder"
    }
    func sanitizeDraft() { if let catalog { BuildEngine.sanitize(&draft, equipment: catalog.equipment, talismans: state.talismans) } }
    func saveBuild() {
        sanitizeDraft()
        if let i = state.loadouts.firstIndex(where: { $0.id == draft.id }) { state.loadouts[i] = draft }
        else { state.loadouts.append(draft) }
        persist(); notice = "已保存“\(draft.name)”"
    }
    func deleteBuild(_ id: UUID) { state.loadouts.removeAll { $0.id == id }; persist() }
    func apply(_ build: Loadout) { draft = build; draft.id = UUID(); section = "builder" }
    func deleteTalisman(_ id: UUID) {
        state.talismans.removeAll { $0.id == id }
        if session.talismanForm?.existingID == id { session.talismanForm = nil }
        if solverTalismanID == id { solverTalismanID = nil }
        if draft.talismanID == id { draft.talismanID = nil; sanitizeDraft() }
        for i in state.loadouts.indices where state.loadouts[i].talismanID == id {
            state.loadouts[i].talismanID = nil
            if let catalog { BuildEngine.sanitize(&state.loadouts[i], equipment: catalog.equipment, talismans: state.talismans) }
        }
        persist()
    }
    func importTalismans() {
        guard let catalog else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.commaSeparatedText, .plainText]; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try TalismanCSV.decode(String(contentsOf: url, encoding: .utf8), skills: catalog.equipment.skills)
            var known = Set(state.talismans.map(\.fingerprint)); var count = 0
            for talisman in imported where known.insert(talisman.fingerprint).inserted { state.talismans.append(talisman); count += 1 }
            persist(); notice = "已导入 \(count) 颗护石，跳过 \(imported.count - count) 条重复记录。"
        } catch { self.error = error.localizedDescription }
    }
    func exportTalismans() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "MyTalisman.csv"; panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try TalismanCSV.encode(state.talismans).write(to: url, atomically: true, encoding: .utf8); notice = "护石 CSV 已导出。" }
        catch { self.error = error.localizedDescription }
    }
    func exportBackup() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "\(game.rawValue)-个人数据.json"; panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; try encoder.encode(state).write(to: url, options: .atomic); notice = "个人数据已导出。" }
        catch { self.error = error.localizedDescription }
    }
    func revealProfile() { NSWorkspace.shared.open(profileURL.deletingLastPathComponent()) }
    func search(_ options: SearchOptions) {
        guard let equipment = catalog?.equipment else { return }
        cancellation?.cancel(); let token = SearchCancellation(); cancellation = token
        isSearching = true; searchReport = nil
        task = Task {
            let result = await Task.detached(priority: .userInitiated) { ArmorSolver(equipment: equipment, options: options, cancellation: token).search() }.value
            guard self.cancellation === token else { return }
            self.searchReport = result; self.isSearching = false
        }
    }

    func useDamageWeapon(_ entry: Entry) {
        let f = entry.fields
        if damageWeaponID != entry.id { weaponAugmentation = WeaponAugmentation() }
        damageWeaponID = entry.id; damageInput.weaponType = f.int("Wpn_Type_ID")
        damageInput.displayedAttack = false
        damageInput.attack = game == .sunbreak ? f.double("Atk") : f.double("TrueRaw")
        damageInput.affinity = f.double("Affinity") * 100
        let element = game == .sunbreak ? f.int("SpAtk1_ID") : (["", "fire", "water", "thunder", "ice", "dragon"].firstIndex(of: f.text("Element")) ?? 0)
        damageInput.element = (1...5).contains(element) ? element : 0
        damageInput.elementValue = damageInput.element == 0 ? 0 : (game == .sunbreak ? f.double("SpAtk1_Pt") : f.double("ElementValue") * 10)
        damageSkills.hiddenElement = f.int("ElementHidden") == 1
        if game == .sunbreak { var combat = sunbreakCombat; combat.loadWeapon(f); sunbreakCombat = combat }
        damageSkills.hasStatus = game == .sunbreak ? f.int("SpAtk1_ID") > 5 || f.int("SpAtk2_ID") > 5 : ["poison", "paralysis", "sleep", "blast"].contains(f.text("Element"))
        if game == .sunbreak {
            let chars = Array(f.text("Sharp"))
            if chars.count == 14 {
                let amounts = stride(from: 0, to: 14, by: 2).map { Int(String(chars[$0...($0+1)])) ?? 0 }.reversed()
                damageInput.sharpness = Array(amounts).lastIndex(where: { $0 > 0 }) ?? 2
            }
        } else { damageInput.sharpness = f.int("SharpLevel") }
        damageType = [5,6].contains(damageInput.weaponType) ? 1 : damageInput.weaponType >= 12 ? 2 : 0
        if let hit = damageMotion?.hits.first { damageType = hit.damageType }
        damageNote = f.int("ElementHidden") == 1 ? "已保留隐藏属性基础值；计算时由“属性解放”或“属性加速”自动决定实际生效值。" : game == .sunbreak ? "已载入未炼化的武器基础值。下方可选择怪异炼化；如果上方手填了炼化后的数值，请关闭炼化开关，避免重复计算。" : "已载入武器基础值；技能增益在右侧自动计算。客制强化可直接修正这里的基础值。"
        if f.int("SpAtk2_ID") > 0 || ((try? JSONDecoder().decode([String].self, from: Data(f.text("ElementPanels").utf8)))?.count ?? 0) > 1 {
            damageNote += " 双属性武器目前载入第一属性；不同手别的属性命中需分开核算。"
        }
        applyDamageZone()
    }
    func useDamageMonster(_ entry: Entry) {
        do {
            let previousState = damageMonsterState
            damageZones = try catalog?.hitzones(entry.id) ?? []
            damageMonsterID = entry.id; damageZoneID = damageZones.first?.id ?? ""
            session.damageTarget = nil
            damageInput.questMultiplier = 1
            if let profile = damageMonsterProfile {
                var target = MonsterTargetSelection()
                target.state = profile.states.contains(previousState) ? previousState : .normal
                session.damageTarget = target
                synchronizeDamageTarget()
                return
            }
            applyDamageZone()
        } catch { self.error = error.localizedDescription }
    }
    func synchronizeDamageTarget() {
        guard session.damageTarget != nil, let profile = damageMonsterProfile else { return }
        if !profile.states.contains(damageMonsterState) { session.damageTarget?.state = .normal }
        guard let form = profile.form(for: damageMonsterState, preferredID: damageFormID) else { return }
        session.damageTarget?.formID = form.id
        let zone = form.zone(preferredID: damageZoneID)
        damageZones = form.zones
        damageZoneID = zone?.id ?? ""
        if automaticDamageTarget { applyDamageZone() }
    }
    func applyDamageZone() {
        if automaticDamageTarget, let profile = damageMonsterProfile {
            do { damageInput.questMultiplier = try profile.multiplier(for: damageMonsterState) }
            catch { self.error = error.localizedDescription; return }
        }
        guard let zone = damageZones.first(where: { $0.id == damageZoneID }) else { damageInput.physicalHitzone = damageHitzones[damageType]; return }
        damageHitzones = [zone.cut, zone.impact, zone.shot]
        damageInput.physicalHitzone = [zone.cut,zone.impact,zone.shot][safe: damageType] ?? zone.cut
        damageInput.elementHitzone = zone.element(damageInput.element)
    }

    func useDamageMotion(_ motion: WeaponMotion?) {
        damageMotionID = motion?.id ?? ""
        if game == .sunbreak && damageInput.weaponType == 4 { session.damageDualBladeMode = -1 }
        damageInput.hits = 1
        if let hit = motion?.hits.first { damageType = hit.damageType; applyDamageZone() }
    }

    var damageMotionMismatch: Bool {
        game == .sunbreak && damageInput.weaponType == 4 && damageDualBladeMode >= 0 && damageMotion.map { $0.dualBladeMode != damageDualBladeMode } == true
    }
    private func synchronizeDualBladeMotion() {
        guard game == .sunbreak, damageInput.weaponType == 4, damageDualBladeMode >= 0,
              let motion = damageMotion,
              let variant = motion.dualBladeVariant(mode: damageDualBladeMode, in: motions) else { return }
        damageMotionID = variant.id
    }
    func expanded(_ key: String) -> Binding<Bool> {
        Binding(get: { self.session.expanded[key] ?? false }, set: { self.session.expanded[key] = $0 })
    }
    func chooserQuery(_ key: String, default value: String = "") -> Binding<String> {
        Binding(get: { self.session.chooserQueries[key] ?? value }, set: { self.session.chooserQueries[key] = $0 })
    }
    func persistSession() {
        guard sessionReady, sessionWritable else { return }
        do { try sessionStore.save(session) }
        catch { self.error = "页面状态未能保存：\(error.localizedDescription)" }
    }
    func flushForUpdate() throws {
        guard writable, sessionWritable else { throw DexError("个人数据当前无法保存，请先处理页面中的保存提示，再更新。") }
        cancellation?.cancel(); cancellation = nil; task?.cancel(); task = nil; isSearching = false
        try sessionStore.save(session)
        try FileManager.default.createDirectory(at: profileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: profileURL, options: .atomic)
    }
    func resetPages() throws {
        try sessionStore.archiveBeforeReset()
        let page = section
        cancellation?.cancel(); cancellation = nil; task?.cancel(); task = nil; isSearching = false
        sessionReady = false
        session = PageSession(game: game); session.section = page; session.solverRequirements = [:]
        damageZones = []; changeSection()
        sessionWritable = true; sessionReady = true
        try sessionStore.save(session)
    }
    func resetCurrentPage() {
        do {
            try sessionStore.archiveBeforeReset()
            if section == "solver" { cancellation?.cancel(); cancellation = nil; task?.cancel(); task = nil; isSearching = false }
            sessionReady = false
            session.clearCurrentPage()
            if section == "damage" { damageZones = [] }
            changeSection()
            sessionWritable = true; sessionReady = true
            try sessionStore.save(session)
            notice = "已清空本页输入；配装、护石和收藏保留。原页面记录已备份到个人数据目录。"
        } catch { sessionReady = true; self.error = "清空未完成：\(error.localizedDescription)" }
    }
    var talismanForm: TalismanForm {
        get { session.talismanForm ?? TalismanForm() }
        set { session.talismanForm = newValue }
    }
}

/// A model per game keeps in-progress forms, drafts and background searches separate.
@MainActor final class GameLibrary: ObservableObject {
    @Published private(set) var current: AppModel
    private var models: [Game: AppModel]
    private let preferenceURL = AppModel.profileRoot().appendingPathComponent("selected-game.txt")
    func flushForUpdate() throws { for model in models.values { try model.flushForUpdate() } }
    init() {
        let url = AppModel.profileRoot().appendingPathComponent("selected-game.txt")
        let game = (try? String(contentsOf: url, encoding: .utf8)).flatMap(Game.init(rawValue:)) ?? .sunbreak
        let model = AppModel(game: game); current = model; models = [game: model]
    }
    func select(_ game: Game) {
        guard game != current.game else { return }
        let next = models[game] ?? AppModel(game: game)
        guard next.catalog != nil else { current.error = next.error ?? "无法载入本作数据"; return }
        models[game] = next; current = next
        do {
            try FileManager.default.createDirectory(at: preferenceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try game.rawValue.write(to: preferenceURL, atomically: true, encoding: .utf8)
        } catch { current.error = "未能保存游戏选择：\(error.localizedDescription)" }
    }
    func resetPages(allGames: Bool) {
        do {
            for game in allGames ? Game.allCases : [current.game] {
                let model = models[game] ?? AppModel(game: game)
                models[game] = model
                try model.resetPages()
            }
            current.notice = "已清空\(allGames ? "三作" : "本作")的页面输入和搜索结果；已保存的配装、护石和收藏保留。原页面记录已备份。"
        } catch { current.error = "清空未完成：\(error.localizedDescription)" }
    }
}
