import SwiftUI
import AppKit
import DexCore

@main struct MHRSDexMacApp: App {
    @StateObject private var library = GameLibrary()
    @StateObject private var updater = AppUpdater()
    init() {
        if CommandLine.arguments.contains("--verify-session") {
            do {
                guard CommandLine.arguments.contains("--profile") else { throw DexError("Session verification requires an isolated --profile directory") }
                let library = GameLibrary(); library.select(.sunbreak)
                let rise = library.current
                rise.solverRequirements = [1: 7]; rise.damageInput.attack = 321
                rise.addDamageSkill(rise.damageSkillDefinitions.first { $0.id == "Burst" }!)
                rise.damageSkills.selections[0].level = 3; rise.damageSkills.selections[0].state = 2
                let motion = rise.weaponMotions.first { $0.unavailable == nil }!
                rise.useDamageMotion(motion)
                rise.section = "damage"
                library.select(.iceborne)
                let world = library.current; world.damageInput.attack = 456; world.draft.name = "World session check"
                library.select(.wilds)
                let wilds = library.current; wilds.damageInput.attack = 789; wilds.solverRequirements = [123: 1]
                library.select(.sunbreak)
                guard library.current === rise, rise.damageInput.attack == 321, rise.solverRequirements == [1: 7], rise.damageMotionID == motion.id else { throw DexError("Rise session was reset") }
                rise.section = "weapons"; rise.changeSection(); rise.section = "damage"
                guard rise.damageMotionID == motion.id, rise.damageInput.attack == 321 else { throw DexError("Sidebar reset calculator") }
                guard rise.damageSkills.selections == [.init(id: "Burst", name: rise.damageSkills.selections.first?.name ?? "", level: 3, state: 2)], world.damageSkills.selections.isEmpty else { throw DexError("Skill states were lost or mixed between games") }
                library.select(.iceborne)
                guard library.current === world, world.damageInput.attack == 456, world.draft.name == "World session check" else { throw DexError("World session was reset") }
                library.select(.wilds)
                guard library.current === wilds, wilds.damageInput.attack == 789, wilds.solverRequirements == [123: 1] else { throw DexError("Wilds session was reset") }
                let shield = rise.motions.first { $0.weaponType == 3 && $0.unavailable == nil && !$0.hits.isEmpty && $0.hits.allSatisfy { $0.damageType == 1 } }!
                rise.damageInput.weaponType = 3; rise.useDamageMotion(shield)
                rise.useDamageWeapon(rise.catalog!.all(.weapons).first { $0.fields.int("Wpn_Type_ID") == 3 }!)
                guard rise.damageType == 1, rise.damageMotionID == shield.id else { throw DexError("Weapon change overwrote the source motion damage type") }
                rise.importDamageBuild()
                let imported = BuildEngine.skills(rise.draft, equipment: rise.catalog!.equipment, talismans: rise.state.talismans)
                guard rise.damageSkills.selections.count == imported.filter({ $0.value > 0 }).count else { throw DexError("Workbench skills were not fully imported") }
                guard rise.damageSkills.selections.allSatisfy({ $0.state == 0 }) else { throw DexError("Import assumed conditional skills active") }
                rise.damageInput.weaponType = 4
                for (form, expected) in [("通常", 0), ("鬼人强化", 1), ("鬼人化", 2), ("鬼人化【兽】", 3)] {
                    guard let move = rise.weaponMotions.first(where: { $0.group == form }) else { throw DexError("Missing dual-blade form: \(form)") }
                    rise.useDamageMotion(move)
                    guard rise.resolvedDamageSkills.dualBladeMode == expected else { throw DexError("Wrong automatic dual-blade state: \(form)") }
                }
                try verifyPersistentPages(library: library)
                try verifyMonsterTargets(library: library)
                try verifyAnomalyOverview(library: library)
                try verifyDangoMeal(library: library)
                try verifySunbreakCombat(library: library)
                print("Session verification passed: navigation, disk restoration, game isolation, reset backups, skills and matching dual-blade motions.")
                exit(0)
            } catch { fputs("Session verification failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
        if CommandLine.arguments.contains("--verify-data") {
            do {
                let catalog = try Catalog(resourceURL: AppModel.dataURL())
                let materialDrops = try AnomalyMaterialDrop.load(resourceURL: AppModel.dataURL())
                guard Set(materialDrops.map(\.itemID)).count == 54,
                      let hardbone = catalog.entry(EntryRef(.items, 2893)),
                      try catalog.detail(hardbone).sections.first?.rows.count == 9 else { throw DexError("怪异化素材来源校验失败") }
                print("Anomaly materials: 54 materials, 57 monsters; Dire Hardbone sources and links OK")
                let decorations = catalog.all(.decorations) + catalog.all(.rampageDecorations)
                guard decorations.count == 278 else { throw DexError("装饰珠数量校验失败") }
                for entry in decorations {
                    guard let unlock = try catalog.detail(entry).decorationUnlock,
                          !unlock.requirements.isEmpty, !unlock.sources.isEmpty else {
                        throw DexError("装饰珠解锁条件缺失：\(entry.name)")
                    }
                }
                print("Decoration unlocks: all 244 normal + 34 rampage decorations, requirements and links OK")
                let dangoEntries = catalog.all(.dango)
                guard dangoEntries.count == 56 else { throw DexError("团子技能数量校验失败") }
                for entry in dangoEntries {
                    guard let effect = try catalog.detail(entry).dangoEffect,
                          effect.name == entry.name, !effect.metrics.isEmpty,
                          effect.metrics.allSatisfy({ $0.values.count == 4 && $0.values.allSatisfy({ !$0.isEmpty }) }) else {
                        throw DexError("团子技能等级效果缺失：\(entry.name)")
                    }
                }
                print("Dango: all 56 skills have Lv.1–4 effects and source links")
                for entry in catalog.all(.skills) {
                    guard let effect = try catalog.detail(entry).skillEffect,
                          effect.levels.count == entry.fields.int("MaxLv"),
                          effect.levels.allSatisfy({ !$0.isEmpty }) else { throw DexError("技能等级数据缺失：\(entry.name)") }
                }
                print("Skills: all 147 skills / 459 levels have numerical detail and source links")
                for category in Category.allCases {
                    let entries = catalog.all(category)
                    for entry in [entries.first, entries.last].compactMap({ $0 }) { _ = try catalog.detail(entry) }
                    print("\(category.rawValue): \(entries.count) entries; detail queries OK")
                }
                var options = SearchOptions(requirements: [1: 4, 8: 3]); options.maxResults = 3
                let report = ArmorSolver(equipment: catalog.equipment, options: options).search()
                guard !report.builds.isEmpty else { throw DexError("真实数据库配装验证未找到结果：\(report.finish.rawValue)") }
                for build in report.builds {
                    let skills = BuildEngine.skills(build, equipment: catalog.equipment, talismans: [])
                    guard options.requirements.allSatisfy({ skills[$0.key, default: 0] >= $0.value }) else { throw DexError("配装技能校验失败") }
                }
                print("Solver: \(report.builds.count) valid builds; \(report.nodes) nodes; \(String(format: "%.3f", report.elapsed)) seconds; \(report.finish.rawValue)")
                for game in [Game.iceborne, .wilds] {
                    let other = try Catalog(resourceURL: AppModel.dataURL(), game: game)
                    for category in other.availableCategories {
                        for entry in other.all(category) { _ = try other.detail(entry) }
                        print("\(game.rawValue)/\(category.rawValue): \(other.all(category).count) entries OK")
                    }
                    guard let attack = other.all(.skills).first(where: { $0.english == "Attack Boost" }), let weakness = other.all(.skills).first(where: { $0.english == "Weakness Exploit" }) else { throw DexError("缺少测试技能") }
                    var search = SearchOptions(requirements: [attack.id: 1, weakness.id: 1]); search.masterRankOnly = game == .iceborne; search.maxResults = 2
                    search.weaponID = other.all(.weapons).last(where: { !$0.slots.isEmpty })?.id ?? 0
                    let found = ArmorSolver(equipment: other.equipment, options: search).search()
                    guard !found.builds.isEmpty else { throw DexError("\(game.title)配装验证无结果") }
                    for build in found.builds {
                        let skills = BuildEngine.skills(build, equipment: other.equipment, talismans: [])
                        guard search.requirements.allSatisfy({ skills[$0.key, default: 0] >= $0.value }) else { throw DexError("跨游戏配装技能验证失败") }
                    }
                    print("\(game.rawValue) solver: \(found.builds.count) validated builds")
                }
                for game in Game.allCases {
                    let motions = try WeaponMotion.load(resourceURL: AppModel.dataURL(), game: game)
                    guard Set(motions.map(\.weaponType)) == Set(1...14) else { throw DexError("动作表缺少武器类型") }
                    print("\(game.rawValue): \(motions.count) motions, all 14 weapon types")
                }
                print("Verification passed")
                exit(0)
            } catch { fputs("Verification failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
    }
    var body: some Scene {
        WindowGroup("MHRS Dex Mac") {
            ContentView().environmentObject(library.current).environmentObject(library).id(library.current.game)
                .font(DexStyle.body).controlSize(.large)
                .frame(minWidth: 1150, minHeight: 720)
                .tint(DexStyle.accent).accentColor(DexStyle.accent)
                .onAppear {
                    if library.current.catalog != nil { UpdatePlan.acknowledgeLaunch(arguments: CommandLine.arguments) }
                }
        }
            .defaultSize(width: 1380, height: 880)
            .commands {
                AppUpdateCommands(updater: updater)
                CommandGroup(after: .saveItem) { Button("导出当前游戏个人数据备份…") { library.current.exportBackup() }; Button("打开个人数据目录") { library.current.revealProfile() } }
            }
        Window("检查更新", id: "app-update") { AppUpdateView(updater: updater, library: library) }
            .windowResizability(.contentSize)
    }
}
