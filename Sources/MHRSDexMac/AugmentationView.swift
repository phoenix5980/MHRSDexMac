import SwiftUI
import DexCore

struct AugmentationPanel: View {
    @EnvironmentObject var model: AppModel
    private var elemental: Bool { model.damageInput.element > 0 && ![12,13].contains(model.damageInput.weaponType) }
    private var dual: Bool { elemental && model.damageInput.weaponType == 4 && model.damageSkills.hasStatus }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider()
            Toggle(isOn: $model.weaponAugmentation.enabled) {
                Label("武器怪异炼化", systemImage: "hammer.circle").font(DexStyle.heading)
            }
            Text("开启后使用上方未炼化的基础值，先加炼化、再计算技能。关闭时保留等级设置。").font(DexStyle.caption).foregroundStyle(.secondary)
            if model.weaponAugmentation.enabled {
                Button("重置炼化选项") { var setup = WeaponAugmentation(); setup.enabled = true; model.weaponAugmentation = setup }.font(DexStyle.caption)
                Picker("槽位扩张", selection: $model.weaponAugmentation.expansionLevel) {
                    Text("未扩张 · 3 槽").tag(0)
                    ForEach(1...7, id: \.self) { Text("Lv.\($0) · \($0 + 3) 槽\($0 == 7 ? "（全解锁）" : "")").tag($0) }
                }
                Text("已用 \(model.weaponAugmentation.slotsUsed) / \(model.weaponAugmentation.capacity) 槽 · 扩张自带的面板加成自动计入")
                    .font(DexStyle.caption).foregroundStyle(model.weaponAugmentation.slotsUsed > model.weaponAugmentation.capacity ? .orange : .secondary)
                level("攻击强化", $model.weaponAugmentation.attackLevel, costs: [0,2,4,6,8]) { "攻击 +\($0 * 5)" }
                level("会心强化", $model.weaponAugmentation.affinityLevel, costs: [0,3,6,8]) { "会心 +\($0 * 5)%" }
                if elemental {
                    level(dual ? "属性／异常强化" : "属性强化", $model.weaponAugmentation.elementLevel, costs: Array(0...8)) {
                        "属性 +\(WeaponAugmentation.elementBonus(weaponType: model.damageInput.weaponType, level: $0, dualElementStatus: dual))"
                    }
                    Button("满槽预设：属性 Lv.8 ＋ 攻击 Lv.1") {
                        var setup = WeaponAugmentation(); setup.enabled = true; setup.expansionLevel = 7
                        setup.elementLevel = 8; setup.attackLevel = 1; model.weaponAugmentation = setup
                    }.font(DexStyle.caption)
                }
                if model.damageSkills.hasStatus && !dual && ![12,13].contains(model.damageInput.weaponType) {
                    level("异常强化", $model.weaponAugmentation.statusLevel, costs: [0,2,4,6,8]) { _ in "异常积蓄" }
                }
                DisclosureGroup("斩味、百龙孔与其他强化", isExpanded: model.expanded("damage-augmentation-other")) {
                    VStack(alignment: .leading, spacing: 12) {
                        if model.damageInput.weaponType < 12 {
                            level("斩味强化", $model.weaponAugmentation.sharpnessLevel, costs: [0,3,5,7,9]) { "长度 +\([0,10,20,30,50][$0])" }
                        }
                        level("百龙孔扩张", $model.weaponAugmentation.rampageLevel, costs: [0,4,7]) { "孔等级 +\($0)" }
                        if model.damageInput.weaponType == 8 {
                            level("炮击等级强化", $model.weaponAugmentation.shellingLevel, costs: [0,2,3]) { "炮击等级 +\($0)" }
                        }
                        Text("这些选项会占用炼化槽。斩味强化延长最高颜色的长度，本次命中仍按上方“当前斩味”计算；百龙技能、炮击专用公式与异常积蓄伤害尚未自动计算。").font(DexStyle.caption).foregroundStyle(.secondary)
                    }.padding(.top, 12)
                }
                if let result = try? model.augmentedWeapon() {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("炼化加成：攻击 +\(result.attackBonus) · 属性 +\(result.elementBonus) · 会心 +\(result.affinityBonus)%")
                        Text("炼化后基础：攻击 \(result.input.attack.formatted()) · 属性 \(result.input.elementValue.formatted()) · 会心 \(result.input.affinity.formatted())%")
                        if result.sharpnessExtension > 0 { Text("最高斩味长度 +\(result.sharpnessExtension)") }
                        if result.statusBonus > 0 { Text("异常积蓄值 +\(result.statusBonus)（不计入普通属性伤害）") }
                    }.font(DexStyle.caption).padding(14).background(DexStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }
                Link("炼化等级与解锁加成来源", destination: URL(string: "https://kuroyonhon.com/mhrisesb/memo/52.php")!).font(DexStyle.caption)
            }
        }.font(DexStyle.secondary)
    }
    private func level(_ title: String, _ selection: Binding<Int>, costs: [Int], bonus: @escaping (Int) -> String) -> some View {
        Picker(title, selection: selection) {
            Text("无").tag(0)
            ForEach(1..<costs.count, id: \.self) { i in Text("Lv.\(i) · \(bonus(i)) · \(costs[i]) 槽").tag(i) }
        }
    }
}
