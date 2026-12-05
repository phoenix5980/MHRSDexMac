import SwiftUI
import DexCore

struct SunbreakCombatPanel: View {
    @EnvironmentObject var model: AppModel
    private var c: SunbreakSetup { model.sunbreakCombat }
    private var actual: SunbreakSetup { model.resolvedDamageSkills.sunbreak ?? c }
    private var weapon: Int { model.damageInput.weaponType }
    private func field<T>(_ key: WritableKeyPath<SunbreakSetup,T>) -> Binding<T> {
        Binding(get:{ c[keyPath:key] },set:{ value in var copy = c; copy[keyPath:key] = value; model.sunbreakCombat = copy })
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Divider()
            DisclosureGroup("武器状态与专用公式",isExpanded:model.expanded("damage-combat")) {
                VStack(alignment:.leading,spacing:14) {
                    Text("武器的炮击、瓶、箭型与猎虫等级自动带入；这里只选择当前战斗状态。每次命中分别取整，附加伤害见右侧逐击明细。")
                        .font(DexStyle.caption).foregroundStyle(.secondary)
                    weaponConditions
                    Picker("任务等级（道具／鬼火）",selection:field(\.questRank)) { Text("下位").tag(0); Text("上位").tag(1); Text("大师位").tag(2) }
                    Picker("攻击旋律",selection:field(\.attackMelody)) { Text("无").tag(0);Text("攻击力 UP").tag(1);Text("气炎旋律").tag(2) }
                    Toggle("属性攻击力 UP 旋律",isOn:field(\.elementMelody))
                    Toggle("会心率 UP 旋律",isOn:field(\.affinityMelody))
                    Toggle("全属性异常无效旋律（耐性 +10）",isOn:field(\.resistanceMelody))
                    if weapon >= 12 {
                        Picker("当前距离",selection:field(\.distance)) { Text("过近").tag(0); Text("有效距离").tag(1); Text("过远").tag(2) }
                        Stepper("贯通命中次数：\(c.piercingHits)",value:field(\.piercingHits),in:1...100)
                        Text("每次贯通命中按当前部位肉质计算；贯穿多个不同部位时请分别核算。").font(DexStyle.caption).foregroundStyle(.secondary)
                    }
                    Toggle("处于拔刀术【技】有效窗口",isOn:field(\.drawWindow))
                    Toggle("本次从收刀开始（拔刀攻击）",isOn:field(\.drawAttack))
                    Picker("异常积蓄命中",selection:field(\.statusProc)) {
                        Text("按概率求期望").tag(0); Text("本次无积蓄").tag(1); Text("本次产生积蓄").tag(2)
                    }
                    if model.damageSkills.dango?.level(24) ?? 0 > 0 {
                        Picker("炮击术强化抽选",selection:field(\.bombardierOutcome)) {
                            Text("按概率求期望").tag(0); Text("通常倍率").tag(1); Text("强化倍率").tag(2)
                        }
                    }
                }.padding(.top,12)
            }.font(DexStyle.heading)
            if model.damageSkills.selections.contains(where: { $0.id == "Dragon Conversion" }) {
                DisclosureGroup("龙气转换 · 基础耐性",isExpanded:model.expanded("damage-resistances")) {
                    VStack(alignment:.leading,spacing:12) {
                        Text("载入工作台技能时同步带入防具基础耐性。下面填写技能和猫饭加成之前的耐性；防御、各属性耐性、激昂、龙气活性及团子会自动联动。").font(DexStyle.caption).foregroundStyle(.secondary)
                        ForEach(0..<5) { index in
                            HStack {
                                Text(["火","水","雷","冰","龙"][index]); Spacer()
                                TextField("基础耐性",value:Binding(get:{c.resistances[index]},set:{v in var copy=c;copy.resistances[index]=v;model.sunbreakCombat=copy}),format:.number)
                                    .textFieldStyle(.roundedBorder).frame(width:90).accessibilityLabel(["火","水","雷","冰","龙"][index]+"基础耐性")
                            }
                        }
                        Toggle("已取得苍书连击耐性奖励",isOn:field(\.conversionBlueBuff))
                    }.padding(.top,12)
                }.font(DexStyle.secondary)
            }
        }
    }
    @ViewBuilder private var weaponConditions: some View {
        Group {
            switch weapon {
            case 1: Toggle("强化纳刀增益中",isOn:field(\.powerSheathe))
            case 2:
                Picker("练气槽颜色",selection:field(\.longSwordGauge)) { Text("无色").tag(0);Text("白").tag(1);Text("黄").tag(2);Text("红").tag(3) }
            case 5: Toggle("冲击爆裂增益中",isOn:field(\.impactBurst))
            case 6: Toggle("铁虫丝响打增益中（自动追加音波）",isOn:field(\.shockwave))
            case 7:
                Picker("锚泊蓄能",selection:field(\.anchorRage)) { Text("未发动").tag(0);Text("红光").tag(1);Text("橙光").tag(2);Text("黄光").tag(3) }
                Toggle("流转突刺增益中",isOn:field(\.spiralThrust))
            case 8:
                LabeledContent("武器炮击",value:["通常","扩散","放射"][(actual.shellingID-1)/8]+" Lv.\((actual.shellingID-1)%8+1)")
                if model.damageWeaponID == 0 {
                    Picker("炮击配置",selection:field(\.shellingID)) {
                        ForEach(1...24,id:\.self) { id in Text(["通常","扩散","放射"][(id-1)/8]+" Lv.\((id-1)%8+1)").tag(id) }
                    }
                }
                Toggle("爆杭炮强化中（斩击／属性）",isOn:field(\.eruptingCannon))
            case 9:
                phialType
                Toggle("高出力状态（自动追加瓶追击）",isOn:field(\.switchAxeAmped))
            case 10:
                phialType
                Toggle("红盾 · 属性强化",isOn:field(\.shieldCharged))
                Toggle("红剑 · 剑强化",isOn:field(\.swordCharged))
                Stepper("装填瓶数：\(c.phialCount)",value:field(\.phialCount),in:0...5)
            case 11:
                Picker("猎虫",selection:field(\.kinsectSpecies)) {
                    ForEach(SunbreakSetup.kinsectNames.indices,id:\.self) { Text(SunbreakSetup.kinsectNames[$0]).tag($0) }
                }
                Picker("猎虫攻击",selection:field(\.kinsectBlunt)) { Text("切断").tag(false);Text("打击").tag(true) }
                Text("武器猎虫等级 \(actual.kinsectLevel) · 力量 \(Int(actual.kinsectPower))").foregroundStyle(DexStyle.accent)
                Picker("精华",selection:field(\.extracts)) { Text("无").tag(0);Text("红").tag(1);Text("红＋白").tag(2);Text("三灯").tag(3) }
            case 12:
                Toggle("长枪管（自动联动零件改造）",isOn:field(\.barrel))
                Toggle("适当射击法",isOn:field(\.criticalFirepower))
                Toggle("垫步射击增益",isOn:field(\.stepShot))
                Toggle("扇旋移动增益中",isOn:field(\.fanningManeuver))
                if model.damageWeaponID == 0 { Toggle("速射",isOn:field(\.rapidFire)) }
                else { Text(actual.rapidFire ? "当前弹种：速射（自动带入）" : "当前弹种：单发").foregroundStyle(DexStyle.accent) }
            case 13: Toggle("强力枪管（自动联动零件改造）",isOn:field(\.barrel))
            case 14:
                Picker("当前装瓶",selection:field(\.bowCoating)) {
                    ForEach(Array(["无","强击瓶","接击瓶","毒瓶","麻痹瓶","睡眠瓶","爆破瓶","减气瓶"].enumerated()),id:\.offset) { Text($0.element).tag($0.offset) }
                }
                Toggle("刚力挽弓增益中",isOn:field(\.herculeanDraw))
                Toggle("箭强化 · 强化距离内",isOn:field(\.boltBoost))
                Toggle("使用刚射【绝】（刚射／刚连射追加积蓄）",isOn:field(\.absolutePowerShot))
                Toggle("命中甲箭刺中的部位（自动追加追击）",isOn:field(\.bowStake))
                Text("蓄力阶段对应箭型：" + actual.bowCharges.map { id in id < 0 ? "无" : ["连射","贯穿","扩散"][(id-1)/5] + "\((id-1)%5+1)" }.joined(separator:" / "))
                    .font(DexStyle.caption).foregroundStyle(DexStyle.accent)
                if actual.bowLastChargeLocked { Text("最高阶段需要「解放弓的蓄力阶段」。").font(DexStyle.caption).foregroundStyle(.secondary) }
            default: EmptyView()
            }
        }.font(DexStyle.secondary)
    }
    private var phialType: some View {
        LabeledContent("武器瓶类型",value:["强击瓶","麻痹瓶","毒瓶","灭龙瓶","强属性瓶","减气瓶","榴弹瓶"][actual.phialType-1])
    }
}
