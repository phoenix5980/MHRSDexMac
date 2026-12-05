import SwiftUI
import DexCore

struct DamageSkillsPanel: View {
    @EnvironmentObject var model: AppModel
    @State private var choosingSkill = false
    private var supported: Set<String> { Set(model.damageSkillDefinitions.map(\.id)) }
    private var unmodelled: [DamageSkillSelection] { model.damageSkills.selections.filter { !supported.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Divider()
            HStack {
                Label("当前技能", systemImage: "sparkles").font(DexStyle.heading)
                Spacer()
                Button { choosingSkill = true } label: { Label("添加", systemImage: "plus") }
            }
            Button { model.importDamageBuild() } label: { Label("载入工作台武器与技能", systemImage: "square.and.arrow.down") }
                .accessibilityIdentifier("import-damage-build")
            Text("选等级与发动状态即可自动计算。工作台导入的条件技能默认未发动；可在下面逐项切换。").font(DexStyle.caption).foregroundStyle(.secondary)
            if model.damageSkills.selections.isEmpty {
                Text("还没有技能。添加攻击、弱点特效或属性强化，结果会实时更新。").foregroundStyle(.secondary).padding(14).dexCard()
            }
            ForEach(model.damageSkills.selections.filter { supported.contains($0.id) }) { skill in
                if let definition = model.damageSkillDefinitions.first(where: { $0.id == skill.id }) {
                    skillRow(skill, definition)
                }
            }
            if !unmodelled.isEmpty {
                DisclosureGroup("未参与计算的技能（\(unmodelled.count)）", isExpanded: model.expanded("damage-unmodelled")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("这些技能已保留，但本页尚未计算其效果，其中也包括辅助、防御技能。若含增伤效果，当前伤害未包含该部分。").font(DexStyle.caption)
                        ForEach(unmodelled) { skill in
                            HStack {
                                Text("\(skill.name) Lv.\(skill.level)")
                                Spacer()
                                Button { remove(skill.id) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).help("移除此项")
                            }
                        }
                    }.padding(.top, 10)
                }.foregroundStyle(.orange)
            }
            if model.game == .sunbreak && model.damageInput.weaponType == 4 {
                Picker("双刀状态", selection: $model.damageDualBladeMode) {
                    Text("跟随所选动作形态").tag(-1)
                    Text("普通状态").tag(0); Text("鬼人强化").tag(1)
                    Text("鬼人化").tag(2); Text("鬼人化【兽】").tag(3)
                }
                Text("当前：\(["普通状态", "鬼人强化 · 属性 ×1.2", "鬼人化 · 属性 ×1.35", "鬼人化【兽】· 攻击 ×1.2"][model.resolvedDamageSkills.dualBladeMode])").font(DexStyle.caption).foregroundStyle(.secondary)
                Text("鬼人槽满不代表两种加成叠加：解除鬼人化后才使用鬼人强化的 ×1.2；鬼人化中使用 ×1.35。改变状态会同步切换同名动作的形态与动作值。").font(DexStyle.caption).foregroundStyle(.secondary)
            }
            if model.game == .sunbreak && model.damageSkills.selections.contains(where: { ["Mail of Hellfire", "Dereliction", "Dragon Conversion", "Furious"].contains($0.id) }) {
                Picker("当前疾替书", selection: $model.damageSkills.scroll) { Text("红书").tag(0); Text("蓝书").tag(1) }.pickerStyle(.segmented)
            }
            if model.game == .wilds {
                Picker("狂龙状态", selection: $model.damageSkills.frenzy) { Text("无／未发动").tag(0); Text("感染中").tag(1); Text("已克服").tag(2) }
            }
            if model.game != .sunbreak {
                Toggle(model.game == .iceborne ? "命中软化部位（弱特追加会心）" : "命中伤口（弱特追加会心）", isOn: $model.damageSkills.wounded)
                if model.damageSkills.wounded && model.game == .wilds {
                    Text("弱特使用伤口形成前的原始肉质：").font(DexStyle.caption).foregroundStyle(.secondary)
                    ForEach(0..<3) { type in
                        HStack {
                            Text(["斩击", "打击", "弹／箭"][type]); Spacer()
                            TextField("原始肉质", value: $model.damageSkills.originalHitzones[type], format: .number)
                                .textFieldStyle(.roundedBorder).frame(width: 90).accessibilityLabel(["原始斩击肉质", "原始打击肉质", "原始弹肉质"][type])
                        }
                    }
                }
                Text("该开关只控制弱特奖励；部位肉质仍使用下方所选状态的数值。").font(DexStyle.caption).foregroundStyle(.secondary)
            }
            DisclosureGroup("携带物与常用增益", isExpanded: model.expanded("damage-buffs")) {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("力量护符", isOn: $model.damageSkills.powercharm)
                    if model.game != .wilds { Toggle("力量之爪", isOn: $model.damageSkills.powertalon) }
                    Picker("鬼人药", selection: $model.damageSkills.demondrug) { Text("未使用").tag(0); Text("鬼人药").tag(1); Text("鬼人药 G").tag(2) }
                    Toggle("怪力种子生效中", isOn: $model.damageSkills.mightSeed)
                    Toggle("鬼人粉尘生效中", isOn: $model.damageSkills.demonPowder)
                }.padding(.top, 12)
            }
        }.font(DexStyle.secondary)
            .sheet(isPresented: $choosingSkill) { DamageSkillChooser().environmentObject(model) }
    }

    private func skillRow(_ skill: DamageSkillSelection, _ definition: DamageSkillDefinition) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(skill.name).fontWeight(.medium)
                Spacer(minLength: 8)
                Picker("等级", selection: binding(skill.id, \.level)) {
                    ForEach(1...definition.maxLevel, id: \.self) { Text("Lv.\($0)").tag($0) }
                }.labelsHidden().frame(width: 90).accessibilityLabel(skill.name + "等级")
                Button { remove(skill.id) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).foregroundStyle(.secondary).help("移除" + skill.name)
            }
            if skill.id == "Agitator" && model.automaticDamageTarget && model.damageMonsterProfile != nil {
                Text("跟随怪物状态：" + (model.damageMonsterState.isEnraged ? "已发动" : "未发动"))
                    .font(DexStyle.caption).foregroundStyle(.secondary)
            } else if definition.conditional {
                Picker("状态", selection: binding(skill.id, \.state)) {
                    ForEach(definition.states.indices, id: \.self) { Text(definition.states[$0]).tag($0) }
                }.labelsHidden().accessibilityLabel(skill.name + "发动状态")
            }
            if !definition.note.isEmpty { Text(definition.note).font(DexStyle.caption).foregroundStyle(.secondary) }
            if let effect = SkillEffects.effect(english: skill.id, game: model.game), let values = effect.level(skill.level) {
                Text(values).font(DexStyle.secondary).lineSpacing(4).textSelection(.enabled)
                if !effect.caveats.isEmpty { Text(effect.caveats.joined(separator: "\n")).font(DexStyle.caption).foregroundStyle(.orange) }
            }
        }.padding(14).dexCard()
    }
    private func binding(_ id: String, _ key: WritableKeyPath<DamageSkillSelection, Int>) -> Binding<Int> {
        Binding(get: { model.damageSkills.selections.first { $0.id == id }?[keyPath: key] ?? 0 }, set: { value in
            if let i = model.damageSkills.selections.firstIndex(where: { $0.id == id }) { model.damageSkills.selections[i][keyPath: key] = value }
        })
    }
    private func remove(_ id: String) { model.damageSkills.selections.removeAll { $0.id == id } }
}

private struct DamageSkillChooser: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    private var query: String { model.chooserQuery("damage:skills").wrappedValue }
    private func name(_ definition: DamageSkillDefinition) -> String {
        model.catalog?.all(.skills).first { $0.english == definition.id }?.name ?? definition.name
    }
    private var skills: [DamageSkillDefinition] {
        model.damageSkillDefinitions.filter { definition in
            let text = name(definition) + " " + definition.name + " " + definition.id
            return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedCaseInsensitiveContains($0) }
        }
    }
    var body: some View {
        VStack(spacing: 16) {
            HStack { Text("添加伤害技能 · \(model.game.title)").font(DexStyle.heading); Spacer(); Button("完成") { dismiss() }.keyboardShortcut(.cancelAction) }
            TextField("搜索技能，如攻击、连击、属性", text: model.chooserQuery("damage:skills")).textFieldStyle(.roundedBorder)
            List(skills) { definition in
                let exists = model.damageSkills.selections.contains { $0.id == definition.id }
                Button { model.addDamageSkill(definition) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(name(definition)).font(DexStyle.body)
                            Text("最高 Lv.\(definition.maxLevel) · " + (definition.conditional ? "选择当前发动状态" : "自动按等级与条件计算")).font(DexStyle.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: exists ? "checkmark.circle.fill" : "plus.circle").foregroundStyle(exists ? DexStyle.accent : .secondary)
                    }.padding(.vertical, 7).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(exists)
            }
            Text("\(model.damageSkillDefinitions.count) 项技能规则 · 可连续添加，再回表单设置等级。技能状态按游戏自动保存，退出重开仍保留。").font(DexStyle.caption).foregroundStyle(.secondary)
        }.padding(24).frame(width: 620, height: 650).controlSize(.large)
    }
}
