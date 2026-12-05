import Foundation
import DexCore

@MainActor func verifyDangoMeal(library: GameLibrary) throws {
    library.select(.sunbreak)
    let model = library.current
    model.section = "damage"; model.resetCurrentPage()
    var meal = DangoMeal()
    meal.slots[0] = .init(skillID: 28, level: 4)
    meal.slots[1] = .init(skillID: 3, level: 2, active: false)
    model.damageSkills.dango = meal
    model.damageSkills.selections = [.init(id: "Mail of Hellfire", level: 3, state: 1)]
    model.damageSkills.scroll = 0
    let resolved = try DamageSkillEngine.resolve(model.damageInput, game: .sunbreak, setup: model.resolvedDamageSkills)
    guard resolved.input.attack == 350 else { throw DexError("Dango did not update the effective panel") }
    model.section = "skills"; library.select(.iceborne)
    guard library.current.damageSkills.dango == nil else { throw DexError("Dango leaked into Iceborne") }
    library.select(.sunbreak); model.section = "damage"
    let reopened = AppModel(game: .sunbreak)
    guard reopened.damageSkills.dango == meal, reopened.damageSkills.scroll == 0,
          reopened.damageSkills.selections == model.damageSkills.selections else { throw DexError("Dango or equipment skills were not restored") }
    reopened.resetCurrentPage()
    guard AppModel(game: .sunbreak).damageSkills.dango == nil else { throw DexError("Dango reset was not saved") }
    print("Dango passed: effective panel, navigation, game isolation, disk restoration and durable page reset.")
}

@MainActor func verifyAnomalyOverview(library: GameLibrary) throws {
    library.select(.sunbreak)
    let model = library.current
    model.section = "anomaly"
    model.anomalyOverview.query = "凶硬骨"
    model.anomalyOverview.useLevel = true; model.anomalyOverview.level = 161
    model.anomalyOverview.selectedID = 2893
    guard model.anomalyMaterials.count == 1,
          model.anomalyMaterials[0].monsters.allSatisfy({ $0.availability(.carve) == "—" }) else { throw DexError("Overview did not filter acquisition level") }
    model.navigate(EntryRef(.monsters, 74)); model.section = "anomaly"
    library.select(.iceborne); library.select(.sunbreak)
    let reopened = AppModel(game: .sunbreak)
    guard reopened.section == "anomaly", reopened.anomalyOverview == model.anomalyOverview,
          reopened.anomalyMaterials.first?.monsters.count == 3 else { throw DexError("Overview filters were not restored") }
    reopened.anomalyOverview.level = 999
    guard reopened.anomalyOverview.level == 300 else { throw DexError("Overview level was not clamped") }
    reopened.resetCurrentPage()
    let cleared = AppModel(game: .sunbreak)
    guard cleared.anomalyOverview == AnomalyOverviewState(), cleared.anomalyMaterials.count == 54 else { throw DexError("Overview reset not durable") }
    print("Anomaly overview passed: level/method filtering, links, game switch, disk restoration and reset.")
}

@MainActor func verifySunbreakCombat(library: GameLibrary) throws {
    library.select(.sunbreak)
    let model = library.current
    model.section = "damage"; model.resetCurrentPage()
    guard let weapon = model.catalog?.all(.weapons).first(where: { $0.fields.int("Wpn_Type_ID") == 10 && $0.fields.int("AxePhial_ID") == 7 }),
          let action = model.motions.first(where: { $0.weaponType == 10 && $0.name == "斧：超高出力属性解放斬り" }) else { throw DexError("Missing combat fixtures") }
    model.useDamageWeapon(weapon); model.useDamageMotion(action)
    model.sunbreakCombat.shieldCharged = true; model.sunbreakCombat.phialCount = 4
    model.damageSkills.selections = [.init(id:"Artillery",level:3)]
    model.damageSkills.dango = DangoMeal(); model.damageSkills.dango?.slots[0] = .init(skillID:24,level:4)
    func result(_ m: AppModel) throws -> DamageSequenceResult {
        try DamageCalculator.calculateSequence(m.augmentedWeapon().input,game:.sunbreak,motion:m.damageMotion,hitzones:m.damageHitzones,skills:m.resolvedDamageSkills)
    }
    let before = try result(model)
    guard before.hits.count == 7 else { throw DexError("Selected phial count not used") }
    model.section = "weapons"; library.select(.wilds); library.select(.sunbreak); model.section = "damage"
    let reopened = AppModel(game:.sunbreak)
    guard reopened.sunbreakCombat.shieldCharged, reopened.sunbreakCombat.phialCount == 4,
          reopened.damageSkills.dango == model.damageSkills.dango,
          try result(reopened).total.expected.total == before.total.expected.total else { throw DexError("Combat state/results not restored") }
    reopened.resetCurrentPage()
    guard AppModel(game:.sunbreak).damageSkills.sunbreak == nil else { throw DexError("Combat reset not saved") }
    print("Sunbreak combat passed: weapon metadata, loaded phials, food, navigation, disk restoration and page reset.")
}

@MainActor func verifyMonsterTargets(library: GameLibrary) throws {
    library.select(.sunbreak)
    let model = library.current
    model.section = "damage"
    guard let espinas = model.catalog?.all(.monsters).first(where: { $0.name == "棘龙" }),
          let diablos = model.catalog?.all(.monsters).first(where: { $0.name == "角龙" }),
          let risen = model.catalog?.all(.monsters).first(where: { $0.name == "怪异克服天彗龙" }) else { throw DexError("Missing monster target fixtures") }
    model.useDamageMonster(espinas); model.damageInput.element = 4; model.applyDamageZone()
    model.damageSkills.selections = [.init(id: "Agitator", level: 5, state: 0), .init(id: "Weakness Exploit", level: 3)]
    guard model.automaticDamageTarget, model.damageInput.physicalHitzone == 30,
          model.damageInput.elementHitzone == 15, model.damageInput.questMultiplier == 1,
          model.resolvedDamageSkills.selections[0].state == 0 else { throw DexError("Normal monster target incorrect") }
    model.damageMonsterState = .enraged
    guard model.damageInput.physicalHitzone == 65, model.damageInput.elementHitzone == 30,
          model.resolvedDamageSkills.selections[0].state == 1 else { throw DexError("Angry hitzones/Agitator were not applied") }
    model.damageMonsterState = .afflicted
    model.useDamageMonster(diablos)
    // First Diablos row is the horn; select the head by source identity.
    model.damageZoneID = model.damageZones.first { $0.name == "头部" }!.id; model.applyDamageZone()
    guard model.damageMonsterState == .afflicted, model.damageInput.questMultiplier == 1.1,
          model.damageHitzones == [45,60,40], model.damageInput.elementHitzone == 25 else { throw DexError("Afflicted multiplier/part incorrect") }
    model.damageType = 1; model.applyDamageZone()
    guard model.damageInput.physicalHitzone == 60 else { throw DexError("Damage type did not use selected part") }
    model.damageInput.element = 2; model.applyDamageZone()
    guard model.damageInput.elementHitzone == 15 else { throw DexError("Weapon element did not refresh hitzone") }
    let reopened = AppModel(game: .sunbreak)
    guard reopened.automaticDamageTarget, reopened.damageMonsterState == .afflicted,
          reopened.damageZoneID == model.damageZoneID, reopened.damageInput.questMultiplier == 1.1,
          reopened.damageInput.physicalHitzone == 60, reopened.damageInput.elementHitzone == 15 else { throw DexError("Target not restored from disk") }
    reopened.damageMonsterState = .normal
    guard reopened.damageInput.questMultiplier == 1, reopened.resolvedDamageSkills.selections[0].state == 0 else { throw DexError("Rage multiplier remained after leaving rage") }
    reopened.damageMonsterState = .afflicted; reopened.useDamageMonster(risen)
    guard reopened.damageMonsterState == .normal, !reopened.damageForms.isEmpty else { throw DexError("Invalid afflicted elder state accepted") }
    reopened.automaticDamageTarget = false
    reopened.damageInput.questMultiplier = 1.17; reopened.damageInput.physicalHitzone = 47
    let manual = AppModel(game: .sunbreak)
    guard !manual.automaticDamageTarget, manual.damageInput.questMultiplier == 1.17,
          manual.damageInput.physicalHitzone == 47,
          manual.damageZones.contains(where: { $0.id == manual.damageZoneID }) else { throw DexError("Manual override not restored") }
    manual.automaticDamageTarget = true
    guard manual.damageInput.questMultiplier == 1 else { throw DexError("Manual and auto multipliers were stacked") }
    manual.resetCurrentPage()
    let cleared = AppModel(game: .sunbreak)
    guard cleared.damageMonsterID == 0, cleared.session.damageTarget == nil,
          cleared.damageInput.questMultiplier == 1 else { throw DexError("Target reset not durable") }
    print("Monster targets passed: automatic hitzones, rage once, Agitator, type/element, reopen, manual override, eligibility and reset.")
}

@MainActor func verifyPersistentPages(library: GameLibrary) throws {
    library.select(.sunbreak)
    let model = library.current
    model.section = "weapons"; model.query = "冰"; model.typeFilter = 4
    model.changeSection()
    let selection = model.selectedID
    model.section = "armor"; model.query = "原初"; model.typeFilter = 2; model.rankFilter = 3
    model.section = "weapons"
    guard model.query == "冰", model.typeFilter == 4, model.selectedID == selection else { throw DexError("Catalog navigation reset independent filters") }
    model.section = "damage"
    model.damageInput.weaponType = 4
    let normal = model.motions.first { $0.id == "sunbreak-4-252" }!
    model.useDamageMotion(normal); model.damageDualBladeMode = 2
    guard model.damageMotion?.id == "sunbreak-4-353", !model.damageMotionMismatch else { throw DexError("Demon mode did not select matching motion") }
    model.damageInput.physicalHitzone = 47; model.damageHitzones = [47, 49, 51]
    model.damageMonsterID = 0; model.damageZoneID = ""
    model.damageInput.elementHitzone = 28
    model.session.expanded["damage-hits"] = true
    model.weaponAugmentation.expansionLevel = 7; model.weaponAugmentation.elementLevel = 8
    model.session.talismanForm = TalismanForm(); model.talismanForm.name = "恢复编辑"
    model.draft.name = "未保存工作台"
    var options = SearchOptions(requirements: [1: 1]); options.maxResults = 1
    model.searchReport = ArmorSolver(equipment: model.catalog!.equipment, options: options).search()
    guard model.searchReport?.builds.isEmpty == false else { throw DexError("Missing solver persistence fixture") }
    // New objects read the same files; no cache from the old GameLibrary is reused.
    let reopened = GameLibrary()
    guard reopened.current.game == .sunbreak else { throw DexError("Game selection was not restored") }
    let restored = reopened.current
    guard restored.section == "damage", restored.damageInput.physicalHitzone == 47,
          restored.damageInput.elementHitzone == 28, restored.damageHitzones == [47,49,51], restored.damageZones.isEmpty,
          restored.damageMotionID == "sunbreak-4-353", restored.damageDualBladeMode == 2,
          restored.weaponAugmentation.expansionLevel == 7, restored.weaponAugmentation.elementLevel == 8,
          restored.session.expanded["damage-hits"] == true, restored.talismanForm.name == "恢复编辑",
          restored.searchReport?.builds.count == 1, !restored.isSearching,
          restored.draft.name == "未保存工作台" else { throw DexError("Incomplete page restoration") }
    restored.section = "armor"
    guard restored.query == "原初", restored.typeFilter == 2, restored.rankFilter == 3 else { throw DexError("Armor filters not restored") }
    restored.section = "weapons"
    guard restored.query == "冰", restored.typeFilter == 4, restored.selectedID == selection else { throw DexError("Weapon filters not restored") }
    reopened.select(.iceborne)
    guard reopened.current.damageInput.attack == 456, reopened.current.draft.name == "World session check" else { throw DexError("Iceborne session not restored") }
    reopened.select(.wilds)
    guard reopened.current.damageInput.attack == 789 else { throw DexError("Wilds session not restored") }
    reopened.resetPages(allGames: true)
    for game in Game.allCases {
        let cleared = AppModel(game: game)
        guard cleared.damageInput.attack == 300, cleared.damageSkills.selections.isEmpty,
              cleared.searchReport == nil, cleared.solverRequirements.isEmpty,
              cleared.session.talismanForm == nil, cleared.draft.weaponID == 0 else { throw DexError("Reset not durable for \(game.rawValue)") }
    }
}
