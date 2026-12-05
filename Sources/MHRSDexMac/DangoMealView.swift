import SwiftUI
import DexCore

struct DangoMealPanel: View {
    @EnvironmentObject var model: AppModel
    private var meal: DangoMeal { model.damageSkills.dango ?? DangoMeal() }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Divider()
            Label("猫饭 · 团子技能", systemImage: "fork.knife").font(DexStyle.heading)
            Text("最多选择 3 种。普通竹签为 2／2／2 级，跃动竹签为 4／3／1 级；按当前已发动的效果计算。").font(DexStyle.caption).foregroundStyle(.secondary)
            HStack {
                Button("普通竹签 2／2／2") { setLevels([2,2,2]) }
                Button("跃动竹签 4／3／1") { setLevels([4,3,1]) }
            }
            ForEach(0..<3) { index in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("第 \(index + 1) 个").foregroundStyle(.secondary)
                        Picker("团子技能", selection: slot(index, \.skillID)) {
                            Text("不选择").tag(0)
                            ForEach(DangoEffects.all) { effect in
                                Text(effect.name).tag(effect.id)
                                    .disabled(meal.slots.enumerated().contains { $0.offset != index && $0.element.skillID == effect.id })
                            }
                        }.labelsHidden().accessibilityLabel("第\(index + 1)个团子技能")
                    }
                    if let effect = DangoEffects.all.first(where: { $0.id == meal.slots[index].skillID }) {
                        HStack {
                            Picker("等级", selection: slot(index, \.level)) {
                                ForEach(1...4, id: \.self) { Text("Lv.\($0)").tag($0) }
                            }.frame(maxWidth: 140).accessibilityLabel("第\(index + 1)个团子等级")
                            Spacer()
                            Toggle("当前发动", isOn: slot(index, \.active)).toggleStyle(.checkbox)
                                .accessibilityLabel("第\(index + 1)个团子当前发动")
                        }
                        if let condition = DangoMeal.condition(effect.id) {
                            Text("条件：" + condition).font(DexStyle.caption).foregroundStyle(.secondary)
                        }
                        Text(DangoMeal.calculationNote(effect.id)).font(DexStyle.caption).foregroundStyle(.secondary)
                        ForEach(effect.metrics.indices, id: \.self) { metric in
                            HStack(alignment: .top) {
                                Text(effect.metrics[metric].label.replacingOccurrences(of: "\n", with: "")).foregroundStyle(.secondary)
                                Spacer(minLength: 12)
                                Text(effect.metrics[metric].values[meal.slots[index].level - 1]).multilineTextAlignment(.trailing).monospacedDigit()
                            }.font(DexStyle.secondary)
                        }
                        if effect.id == 14 {
                            Picker("射击术触发", selection: field(\.marksmanOutcome)) {
                                Text("按概率计算期望").tag(0)
                                Text("本次未触发").tag(1)
                                Text("本次已触发").tag(2)
                            }
                        }
                        if effect.id == 30 && model.damageSkills.mightSeed {
                            Picker("当前同组增益", selection: field(\.preferTrainer)) {
                                Text("怪力种子 +10").tag(false)
                                Text("团子健身术").tag(true)
                            }
                        }
                        if !effect.caveats.isEmpty {
                            Text(effect.caveats.joined(separator: "\n")).font(DexStyle.caption).foregroundStyle(.orange)
                        }
                    }
                }.padding(14).dexCard()
            }
        }.font(DexStyle.secondary)
    }

    private func slot<Value>(_ index: Int, _ key: WritableKeyPath<DangoSelection, Value>) -> Binding<Value> {
        Binding(get: { meal.slots[index][keyPath: key] }, set: { value in
            var copy = meal; copy.slots[index][keyPath: key] = value; model.damageSkills.dango = copy
        })
    }
    private func field<Value>(_ key: WritableKeyPath<DangoMeal, Value>) -> Binding<Value> {
        Binding(get: { meal[keyPath: key] }, set: { value in
            var copy = meal; copy[keyPath: key] = value; model.damageSkills.dango = copy
        })
    }
    private func setLevels(_ levels: [Int]) {
        var copy = meal
        for i in levels.indices { copy.slots[i].level = levels[i] }
        model.damageSkills.dango = copy
    }
}
