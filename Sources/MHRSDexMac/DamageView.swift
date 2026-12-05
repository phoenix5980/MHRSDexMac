import SwiftUI
import DexCore

struct DamageView: View {
    @EnvironmentObject var model: AppModel
    @State private var chooser: ChooserRequest?
    @State private var choosingMotion = false
    private var result: Result<DamageSequenceResult, Error> { Result {
        guard !model.damageMotionMismatch else { throw DexError("此动作没有所选双刀状态的对应版本。请选择相应形态的动作，或将双刀状态设为“跟随所选动作形态”。") }
        if model.automaticDamageTarget && model.damageMonsterProfile == nil {
            throw DexError(model.monsterStateError ?? "所选怪物的状态资料不可用，请重新选择怪物。")
        }
        return try DamageCalculator.calculateSequence(model.augmentedWeapon().input, game: model.game, motion: model.damageMotion, hitzones: model.damageHitzones, skills: model.resolvedDamageSkills, damageType: model.damageType)
    } }
    var body: some View {
        HSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("伤害计算器").font(DexStyle.title)
                        Text(model.game.title + " · 动作伤害与会心期望").font(DexStyle.secondary).foregroundStyle(.secondary)
                    }
                    weaponPanel
                    if model.game == .sunbreak { AugmentationPanel() }
                    if model.game == .sunbreak { SunbreakCombatPanel() }
                    if model.game == .sunbreak { DangoMealPanel() }
                    DamageSkillsPanel()
                    targetPanel
                    motionPanel
                }.padding(28)
            }.frame(minWidth: 420, idealWidth: 465, maxWidth: 510).background(DexStyle.canvas)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    outputPanel
                    modifiersPanel
                    VStack(alignment: .leading, spacing: 12) {
                        Text("计算口径").font(DexStyle.heading)
                        Text("从武器基础面板出发，按本作技能等级和当前发动状态自动换算。物理使用动作值；属性按每一击的属性补正与肉质计算。").font(DexStyle.secondary)
                        Text(model.game == .wilds ? "荒野的物理、属性各保留一位小数后相加。" : "物理、属性各四舍五入为整数后相加。")
                        Text("会心期望按取整后的各分支加权；负会心仅降低物理。近战使用斩味，弓弩不使用斩味。").font(DexStyle.secondary)
                        Text(model.game == .sunbreak ? "按当前发动状态逐击计算，包含炮击、瓶、音波、猎虫、属性弹和团子。贯通命中次数与武器状态在左侧选择；不会模拟动作中途叠层、寒气消耗或整场狩猎的异常触发次数。" : "整套动作使用当前技能状态，不模拟中途叠层或持续时间；本作专用公式仍以条目提示为准。").font(DexStyle.caption).foregroundStyle(.secondary)
                        Link("参考本作公式与动作值 · kuroyonhon", destination: model.game.calculatorURL).font(DexStyle.secondary)
                    }.padding(22).dexCard()
                }.padding(28).frame(maxWidth: 900).frame(maxWidth: .infinity, alignment: .topLeading)
            }.frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity).background(DexStyle.surface)
        }.sheet(item: $chooser) { EntryChooser(request: $0).environmentObject(model) }
            .sheet(isPresented: $choosingMotion) { MotionChooser().environmentObject(model) }
    }
    private var weaponPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("武器基础面板", "hammer")
            Button {
                chooser = ChooserRequest(title: "选择计算武器", category: .weapons, choose: { model.useDamageWeapon($0) })
            } label: { Label(model.damageWeaponID > 0 ? model.catalog?.name(.weapons, model.damageWeaponID) ?? "选择武器" : "从本作图鉴选择武器", systemImage: "list.bullet") }.frame(maxWidth: .infinity, alignment: .leading)
            if let weapon = model.catalog?.entry(EntryRef(.weapons, model.damageWeaponID)) {
                Text("基础属性：\(weapon.elementSummary)").foregroundStyle(DexStyle.accent)
            }
            if model.draft.weaponID > 0 {
                Button("载入工作台武器") { if let entry = model.catalog?.entry(EntryRef(.weapons, model.draft.weaponID)) { model.useDamageWeapon(entry) } }.buttonStyle(.link)
            }
            Picker("武器类型", selection: $model.damageInput.weaponType) { ForEach(1..<weaponTypes.count, id: \.self) { Text(weaponTypes[$0]).tag($0) } }
                .onChange(of: model.damageInput.weaponType) { old, new in
                    if model.damageInput.displayedAttack {
                        model.damageInput.attack *= DamageCalculator.displayFactor(game: model.game, weaponType: new) / DamageCalculator.displayFactor(game: model.game, weaponType: old)
                    }
                    model.useDamageMotion(nil)
                    model.weaponAugmentation = WeaponAugmentation()
                }
            if model.game != .sunbreak {
                Picker("攻击口径", selection: Binding(get: { model.damageInput.displayedAttack }, set: { displayed in
                    let factor = DamageCalculator.displayFactor(game: model.game, weaponType: model.damageInput.weaponType)
                    if displayed != model.damageInput.displayedAttack { model.damageInput.attack *= displayed ? factor : 1 / factor }
                    model.damageInput.displayedAttack = displayed
                })) { Text("实际攻击").tag(false); Text("游戏显示攻击").tag(true) }.pickerStyle(.segmented)
            }
            number(model.damageInput.displayedAttack ? "基础显示攻击" : "基础实际攻击", $model.damageInput.attack)
            number("基础会心率", $model.damageInput.affinity, suffix: "%")
            Picker("属性种类", selection: $model.damageInput.element) { ForEach(DamageCalculator.elements.indices, id: \.self) { Text(DamageCalculator.elements[$0]).tag($0) } }
                .onChange(of: model.damageInput.element) { _, _ in model.applyDamageZone() }
            number(model.game == .sunbreak ? "属性面板" : "属性显示值（÷10）", $model.damageInput.elementValue).disabled(model.damageInput.element == 0)
            if model.game == .iceborne { Toggle("属性为隐藏／未解放", isOn: $model.damageSkills.hiddenElement) }
            if model.game == .sunbreak { Toggle("武器可产生异常积蓄", isOn: $model.damageSkills.hasStatus) }
            if model.damageInput.weaponType < 12 {
                Picker("当前斩味", selection: $model.damageInput.sharpness) { ForEach(0..<(model.game == .wilds ? 6 : 7), id: \.self) { Text(DamageCalculator.sharpnessNames[$0] + "斩").tag($0) } }
            }
            if !model.damageNote.isEmpty { Text(model.damageNote).font(DexStyle.caption).foregroundStyle(.secondary) }
        }.font(DexStyle.secondary)
    }
    private var targetPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Divider()
            sectionTitle("怪物与肉质", "pawprint")
            Button {
                chooser = ChooserRequest(title: "选择计算对象", category: .monsters, choose: { model.useDamageMonster($0) })
            } label: { Label(model.damageMonsterID > 0 ? model.catalog?.name(.monsters,model.damageMonsterID) ?? "选择怪物" : "从本作图鉴选择怪物", systemImage: "list.bullet") }
            if let profile = model.damageMonsterProfile {
                Toggle("自动带入状态与肉质", isOn: $model.automaticDamageTarget)
                if model.automaticDamageTarget {
                    Picker("怪物状态", selection: $model.damageMonsterState) {
                        ForEach(profile.states) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented)
                    if model.damageForms.count > 1 {
                        Picker("特殊形态", selection: $model.damageFormID) {
                            ForEach(model.damageForms) { Text($0.name).tag($0.id) }
                        }
                    }
                    Text("\(model.damageMonsterState.title) · 伤害倍率 ×\(format(model.damageInput.questMultiplier))")
                        .fontWeight(.semibold).foregroundStyle(DexStyle.accent)
                    Text("愤怒会自动切换对应肉质；破坏、劫炎、斗气硬化等可在形态或部位中选择。").font(DexStyle.caption).foregroundStyle(.secondary)
                    if model.damageMonsterState == .afflicted {
                        Text("使用本怪物的怒后倍率，不叠加额外凶化倍率；破核伤害另算。").font(DexStyle.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("手动模式：保留自定义肉质与倍率。开启自动带入后使用所选怪物的数据。").font(DexStyle.caption).foregroundStyle(.secondary)
                }
            } else if let error = model.monsterStateError {
                Text(error).font(DexStyle.caption).foregroundStyle(.orange)
            }
            if !model.damageZones.isEmpty {
                Picker(model.automaticDamageTarget ? "命中部位" : "部位／状态", selection: $model.damageZoneID) { ForEach(model.damageZones) { Text($0.name).tag($0.id) } }
                    .onChange(of: model.damageZoneID) { _, _ in model.applyDamageZone() }
            } else if model.damageMonsterID > 0 { Text("此条目未收录肉质，请手动填写。").font(DexStyle.caption).foregroundStyle(.secondary) }
            Picker("伤害类型", selection: $model.damageType) { Text("斩击").tag(0); Text("打击").tag(1); Text("弹／箭").tag(2) }.pickerStyle(.segmented)
                .disabled(model.damageMotion != nil)
                .onChange(of: model.damageType) { _, _ in model.applyDamageZone() }
            if model.automaticDamageTarget {
                LabeledContent("斩击／打击／弹", value: model.damageHitzones.map(format).joined(separator: " / "))
                let element = model.damageMotion?.hits.first(where: { $0.elementType != nil })?.elementType ?? model.damageInput.element
                let hitzone = model.resolvedDamageSkills.sunbreak?.elementHitzones?[safe: element-1] ?? model.damageInput.elementHitzone
                LabeledContent(element == 0 ? "属性肉质（无元素）" : DamageCalculator.elements[element] + "属性肉质", value: format(hitzone))
                if let profile = model.damageMonsterProfile, let url = URL(string: profile.source) {
                    Link("查看本怪物的肉质与怒后数据", destination: url).font(DexStyle.caption)
                }
            } else {
                if let motion = model.damageMotion, Set(motion.hits.map(\.damageType)).count > 1 {
                    ForEach(0..<3) { type in number(["斩击肉质", "打击肉质", "弹／箭肉质"][type], $model.damageHitzones[type]) }
                    Text("此动作混合伤害类型，各击使用对应肉质。").font(DexStyle.caption).foregroundStyle(.secondary)
                } else {
                    number("物理肉质", Binding(get: { model.damageInput.physicalHitzone }, set: { model.damageInput.physicalHitzone = $0; model.damageHitzones[model.damageType] = $0 }))
                }
                number("属性肉质", $model.damageInput.elementHitzone)
                number("任务／怒态／状态倍率", $model.damageInput.questMultiplier, suffix: "×")
                if model.game != .sunbreak {
                    Text("肉质可手动调整。冰原软化、荒野伤口或特殊形态请使用对应部位数值；仅标作“记录”的数据不推断状态。").font(DexStyle.caption).foregroundStyle(.secondary)
                }
            }
        }.font(DexStyle.secondary)
    }
    private var motionPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Divider(); sectionTitle("动作与属性补正", "figure.fencing")
            Button { choosingMotion = true } label: {
                HStack { VStack(alignment: .leading, spacing: 6) {
                    Text(model.damageMotion?.name ?? "自定义动作").multilineTextAlignment(.leading)
                    Text("\(weaponTypes[model.damageInput.weaponType]) · \(model.weaponMotions.count) 条来源动作").font(DexStyle.caption).foregroundStyle(.secondary)
                }; Spacer(); Image(systemName: "chevron.up.chevron.down") }
            }
            if let motion = model.damageMotion {
                Text(motion.group).foregroundStyle(DexStyle.accent)
                Text("动作值：\(motion.displayedMotion)").textSelection(.enabled)
                Text("属性补正：\(motion.elementText)").textSelection(.enabled)
                if !motion.notes.isEmpty { Text(motion.notes).font(DexStyle.caption).foregroundStyle(.secondary) }
                HStack { Button("改用自定义") { model.useDamageMotion(nil) }.buttonStyle(.link); Spacer(); Link("查看动作来源", destination: motion.source) }
            } else {
                number("单次命中动作值", $model.damageInput.motionValue)
                number("动作属性补正", $model.damageInput.elementMotion, suffix: "×")
            }
            Stepper("动作重复次数：\(model.damageInput.hits)", value: $model.damageInput.hits, in: 1...1000)
            if let error = model.motionError { Text(error).foregroundStyle(.orange) }
            Text("动作表保留来源日文名称及形态；可用“螺旋斩”等常用中文词搜索。表中未注明的普通命中属性补正按 ×1，弩的物理弹为 ×0。").font(DexStyle.caption).foregroundStyle(.secondary)
        }.font(DexStyle.secondary)
    }
    private var modifiersPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            DisclosureGroup("高级 · 额外修正", isExpanded: model.expanded("damage-advanced")) {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle("手动覆盖会心倍率", isOn: $model.damageSkills.manualCritical)
                    if model.damageSkills.manualCritical {
                        number("正会心物理倍率", $model.damageInput.criticalMultiplier, suffix: "×")
                        number("正会心属性倍率", $model.damageInput.criticalElementMultiplier, suffix: "×")
                    }
                    number("物理额外倍率", $model.damageInput.physicalMultiplier, suffix: "×")
                    number("属性额外倍率", $model.damageInput.elementMultiplier, suffix: "×")
                    Text("默认无需修改。超会心、属性会心已由技能自动计算；额外倍率只用于尚未自动处理的效果，避免再次填入已发动技能的倍率。").font(DexStyle.caption).foregroundStyle(.secondary)
                }.padding(.top, 16)
            }.font(DexStyle.secondary)
        }.padding(22).dexCard()
    }
    @ViewBuilder private var outputPanel: some View {
        switch result {
        case .failure(let error): Label(error.localizedDescription, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).padding(22).dexCard()
        case .success(let sequence):
            let result = sequence.total
            VStack(alignment: .leading, spacing: 20) {
                Text("本动作期望伤害 · \(sequence.hits.count) 段").font(DexStyle.heading).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 10) { Text(format(result.expected.total)).font(.system(size: 52, weight: .bold, design: .rounded)).foregroundStyle(DexStyle.accent); Text("伤害").font(DexStyle.secondary).foregroundStyle(.secondary) }
                Grid(alignment: .trailing, horizontalSpacing: 20, verticalSpacing: 16) {
                    GridRow { Text("本动作"); Text("物理"); Text("属性"); Text("合计") }.foregroundStyle(.secondary)
                    damageRow("无会心", result.normal)
                    damageRow("正会心", result.critical)
                    if sequence.effectiveInputs.contains(where: { $0.affinity < 0 }) { damageRow("负会心", result.negative) }
                    damageRow("期望", result.expected)
                }.font(DexStyle.secondary).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
                Divider()
                HStack { Text("重复 \(model.damageInput.hits) 次合计"); Spacer(); Text(format(result.expectedTotal)).font(DexStyle.heading) }
                let hasWeaponPanel = sequence.calculatedHits.first?.formula == nil || ["elementAmmo","rawFixed","rawFixedSharp","impactPhial","elementPhial","ammoFixed"].contains(sequence.calculatedHits.first?.formula ?? "")
                if hasWeaponPanel { Text("实际攻击 \(format(result.trueAttack)) · 本击属性 \(format(result.trueElement))").font(DexStyle.caption).foregroundStyle(.secondary) }
                else { Text("此动作使用炮击等级、猎虫力量或道具固定威力，已独立于普通武器面板计算。").font(DexStyle.caption).foregroundStyle(.secondary) }
                if hasWeaponPanel, let effective = sequence.effectiveInputs.first {
                    let affinities = sequence.effectiveInputs.map(\.affinity)
                    let low = affinities.min() ?? 0, high = affinities.max() ?? 0
                    VStack(alignment: .leading, spacing: 9) {
                        Label("技能生效后 · 当前命中", systemImage: "sparkles").fontWeight(.semibold)
                        Text("会心率 \(format(low))\(low == high ? "" : "–" + format(high))% · 正会心 ×\(format(effective.criticalMultiplier)) · 属性会心 ×\(format(effective.criticalElementMultiplier))")
                        Text("本击属性值 \(format(effective.roundElementBeforeHitzone ? (effective.elementValue / 10).rounded() * 10 : effective.elementValue))" + (model.game == .sunbreak ? "" : "（显示单位）"))
                        if low != high { Text("混合动作的弱特按各击肉质分别计算。").foregroundStyle(.secondary) }
                        if model.damageSkills.manualCritical { Text("正在使用手动会心倍率覆盖。").foregroundStyle(.orange) }
                    }.font(DexStyle.caption).padding(14).frame(maxWidth: .infinity, alignment: .leading).background(DexStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }
                ForEach(sequence.skillNotes, id: \.self) { note in Text(note).font(DexStyle.caption).foregroundStyle(.orange) }
                if sequence.statusBuildup > 0 || sequence.stunBuildup > 0 || sequence.exhaustBuildup > 0 {
                    Text("积蓄期望：异常 \(format(sequence.statusBuildup)) · 眩晕 \(format(sequence.stunBuildup)) · 减气 \(format(sequence.exhaustBuildup))")
                        .font(DexStyle.secondary)
                    Text("积蓄不是直接伤害；眩晕只在适用部位计入。中毒／爆破的实际触发还受怪物耐性、既有积蓄与战斗经过影响。").font(DexStyle.caption).foregroundStyle(.secondary)
                }
                let known = Set(model.damageSkillDefinitions.map(\.id))
                if model.damageSkills.selections.contains(where: { !known.contains($0.id) }) {
                    Label("部分导入技能未参与伤害计算，见左侧技能列表。", systemImage: "exclamationmark.circle").font(DexStyle.caption).foregroundStyle(.orange)
                }
                if model.damageMotion != nil {
                    DisclosureGroup("逐击明细（期望值）", isExpanded: model.expanded("damage-hits")) {
                        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 12) {
                            GridRow { Text("击"); Text("动作值"); Text("属性 ×"); Text("会心%"); Text("物理"); Text("属性"); Text("合计") }.foregroundStyle(.secondary)
                            ForEach(sequence.hits.indices, id: \.self) { index in
                                let hit = sequence.hits[index].expected
                                GridRow { Text(sequence.calculatedHits[index].label ?? "\(index + 1)"); Text(format(sequence.effectiveInputs[index].motionValue)); Text(format(sequence.effectiveInputs[index].elementMotion)); Text(format(sequence.effectiveInputs[index].affinity)); Text(format(hit.physical)); Text(format(hit.element)); Text(format(hit.total)) }
                            }
                        }.font(DexStyle.caption).monospacedDigit().padding(.top, 14)
                    }.font(DexStyle.secondary)
                }
            }.padding(26).background(DexStyle.canvas, in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).stroke(DexStyle.border))
        }
    }
    private func damageRow(_ label: String, _ hit: DamageResult.Hit) -> some View { GridRow { Text(label); Text(format(hit.physical)); Text(format(hit.element)); Text(format(hit.total)).fontWeight(.semibold) } }
    private func format(_ number: Double) -> String { number.formatted(.number.precision(.fractionLength(0...2))) }
    private func sectionTitle(_ title: String, _ symbol: String) -> some View { Label(title, systemImage: symbol).font(DexStyle.heading) }
    private func number(_ title: String, _ binding: Binding<Double>, suffix: String = "") -> some View {
        HStack { Text(title).font(DexStyle.secondary); Spacer(minLength: 12); TextField(title, value: binding, format: .number.precision(.fractionLength(0...4))).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 110).accessibilityLabel(title); if !suffix.isEmpty { Text(suffix).foregroundStyle(.secondary).frame(width: 16) } }
    }
}

private struct MotionChooser: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    private var query: String { model.chooserQuery("damage:motions").wrappedValue }
    private var group: String { model.chooserQuery("damage:motion-group-\(model.damageInput.weaponType)", default: "全部形态").wrappedValue }
    private var groups: [String] { ["全部形态"] + Array(Set(model.weaponMotions.map(\.group))).sorted() }
    private var entries: [WeaponMotion] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return model.weaponMotions.filter { motion in (group == "全部形态" || motion.group == group) && words.allSatisfy { motion.searchText.localizedCaseInsensitiveContains($0) } }
    }
    var body: some View {
        VStack(spacing: 16) {
            HStack { Text("\(weaponTypes[model.damageInput.weaponType]) · 选择动作").font(DexStyle.heading); Spacer(); Button("完成") { dismiss() }.keyboardShortcut(.cancelAction) }
            HStack { TextField("搜索动作名称或中文关键词", text: model.chooserQuery("damage:motions")).textFieldStyle(.roundedBorder); Picker("形态", selection: model.chooserQuery("damage:motion-group-\(model.damageInput.weaponType)", default: "全部形态")) { ForEach(groups, id: \.self) { Text($0) } }.frame(width: 210) }
            Button("使用自定义动作值与属性补正") { model.useDamageMotion(nil); dismiss() }.frame(maxWidth: .infinity, alignment: .leading)
            List(entries) { motion in
                Button { model.useDamageMotion(motion); dismiss() } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .top) { Text(motion.name).font(DexStyle.body.weight(.medium)); Spacer(); Text(motion.group).foregroundStyle(.secondary) }
                        Text("动作值 \(motion.displayedMotion)").lineLimit(3).foregroundStyle(.secondary)
                        Text("属性补正 \(motion.elementText.replacingOccurrences(of: "\n", with: "；"))").lineLimit(2).foregroundStyle(.secondary)
                        if motion.unavailable != nil { Text("专用公式 · 可查看动作参数").font(DexStyle.caption).foregroundStyle(.orange) }
                    }.font(DexStyle.secondary).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.listStyle(.inset)
            Text("\(entries.count) 条 · kuroyonhon 动作表离线快照 · 同名动作按形态保留").font(DexStyle.caption).foregroundStyle(.secondary)
        }.padding(24).frame(width: 760, height: 680).controlSize(.large)
    }
}
