import SwiftUI
import DexCore

struct SolverView: View {
    @EnvironmentObject var model: AppModel
    @State private var chooser: ChooserRequest?
    var body: some View {
        HSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("自动配装").font(DexStyle.title)
                        Text("设定目标技能，寻找合适的猎装。").font(DexStyle.secondary).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 18) {
                        Picker("装备性别", selection: $model.solverGender) { Text("男性").tag(1); Text("女性").tag(2) }.pickerStyle(.segmented)
                        if model.game != .wilds { Toggle("仅使用大师位防具", isOn: $model.solverMasterOnly) }
                        Toggle("使用工作台武器的技能与插槽", isOn: $model.solverUseDraftWeapon)
                        if model.solverUseDraftWeapon { Text(model.draft.weaponID > 0 ? model.catalog?.name(.weapons,model.draft.weaponID) ?? "" : "工作台未选择武器，按无武器插槽计算。").font(DexStyle.caption).foregroundStyle(.secondary) }
                        Picker("护石", selection: $model.solverTalismanID) { Text("不使用护石").tag(nil as UUID?); ForEach(model.state.talismans) { Text($0.name + " · " + talismanLabel($0, catalog: model.catalog)).tag(Optional($0.id)) } }
                    }.disabled(model.isSearching)
                    Divider()
                    HStack {
                        Text("目标技能").font(DexStyle.heading); Spacer()
                        Button { chooser = ChooserRequest(title: "添加目标技能", category: .skills, filter: { model.solverRequirements[$0.id] == nil && !["set", "group"].contains($0.fields.text("SkillKind")) }, choose: { model.solverRequirements[$0.id] = 1 }) } label: { Label("添加", systemImage: "plus") }.disabled(model.isSearching)
                    }
                    ForEach(model.solverRequirements.keys.sorted(), id: \.self) { id in
                        HStack {
                            Text(model.catalog?.name(.skills,id) ?? "技能").frame(maxWidth: .infinity, alignment: .leading)
                            let limit = model.catalog?.equipment.skills.first { $0.id == id }?.maxLevel ?? 1
                            Stepper(value: Binding(get: { model.solverRequirements[id] ?? 1 }, set: { model.solverRequirements[id] = $0 }), in: 1...max(1,limit)) { Text("Lv.\(model.solverRequirements[id] ?? 1)").font(.system(size: 17, design: .rounded)).monospacedDigit().frame(width: 45) }.fixedSize()
                            Button { model.solverRequirements.removeValue(forKey: id) } label: { Image(systemName: "minus.circle").foregroundStyle(.secondary) }.buttonStyle(.plain).help("删除目标技能")
                        }.padding(14).dexCard().disabled(model.isSearching)
                    }
                    if model.isSearching {
                        HStack { ProgressView().controlSize(.small); Text("正在寻找满足条件的组合…").font(DexStyle.secondary); Spacer(); Button("取消") { model.cancellation?.cancel() } }
                    } else {
                        Button {
                            var options = SearchOptions(requirements: model.solverRequirements)
                            options.gender = model.solverGender; options.masterRankOnly = model.solverMasterOnly
                            options.weaponID = model.solverUseDraftWeapon ? model.draft.weaponID : 0
                            options.talisman = model.state.talismans.first { $0.id == model.solverTalismanID }
                            model.search(options)
                        } label: { Label("开始配装", systemImage: "sparkle.magnifyingglass").frame(maxWidth: .infinity).padding(.vertical, 6) }.buttonStyle(.borderedProminent).disabled(model.solverRequirements.isEmpty)
                    }
                    Text("搜索单件装备技能、护石与装饰珠；套装件数、怪异炼化和条件增益不作为搜索目标。荒野区分武器孔与防具孔。最多显示 20 套方案，相同目标能力的装备会合并；结果不是全部组合，也不保证防御最高。").font(DexStyle.caption).foregroundStyle(.secondary).lineSpacing(5)
                }.padding(28)
            }.frame(minWidth: 400, idealWidth: 440, maxWidth: 460).background(DexStyle.canvas)
            results.frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }.sheet(item: $chooser) { EntryChooser(request: $0).environmentObject(model) }
    }
    @ViewBuilder private var results: some View {
        if let report = model.searchReport {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack { Text("\(report.builds.count) 套可用方案").font(DexStyle.heading); Spacer(); Text(String(format: "%.2f 秒", report.elapsed)).font(DexStyle.caption).foregroundStyle(.secondary) }
                    Label(status(report), systemImage: report.finish == .cancelled || report.finish == .timeLimit ? "clock" : "checkmark.circle").font(DexStyle.secondary).foregroundStyle(.secondary)
                    if report.builds.isEmpty { Text(report.finish == .exhausted ? "在当前基础技能模型与筛选条件下没有匹配方案。可以降低目标等级、增加护石或放宽防具等级。" : "本次搜索尚未找到方案；未完成搜索不能说明无解。可以调整条件后重试。").font(DexStyle.body).padding(.vertical) }
                    ForEach(report.builds) { build in
                        VStack(alignment: .leading, spacing: 14) {
                            HStack { Text(build.name).font(DexStyle.heading); Spacer(); Button("载入工作台") { model.apply(build) }.font(DexStyle.secondary).buttonStyle(.bordered) }
                            ForEach(0..<5, id: \.self) { i in HStack(spacing: 14) { Text(armorParts[i + 1]).font(DexStyle.secondary).foregroundStyle(.secondary).frame(width: 34, alignment: .leading); Text(model.catalog?.name(.armor,build.armorIDs[i]) ?? "").font(DexStyle.body); Spacer() } }
                            if !build.decorations.isEmpty {
                                Divider()
                                let counts = build.decorations.values.reduce(into: [Int:Int]()) { $0[$1,default: 0] += 1 }
                                Text(counts.keys.sorted().map { "\(model.catalog?.name(.decorations,$0) ?? "") ×\(counts[$0]!)" }.joined(separator: " · ")).font(DexStyle.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }.padding(22).background(DexStyle.canvas, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(DexStyle.border))
                    }
                }.padding(28).frame(maxWidth: 920, alignment: .leading).frame(maxWidth: .infinity, alignment: .top)
            }.background(DexStyle.surface)
        } else { EmptyPanel(title: model.isSearching ? "正在检索配装" : "从目标技能开始", symbol: "sparkle.magnifyingglass", description: "选择左侧的目标技能后开始搜索。方案会包含五件防具和装饰珠，可直接载入工作台。") }
    }
    private func status(_ report: SearchReport) -> String {
        switch report.finish {
        case .exhausted: return "已完成当前候选范围的搜索。"
        case .limit: return "已达到 20 套展示上限，更多组合未继续展开。"
        case .timeLimit: return "已达到本次搜索时限，保留已找到的有效方案。"
        case .cancelled: return "搜索已取消，保留已找到的有效方案。"
        }
    }
}
