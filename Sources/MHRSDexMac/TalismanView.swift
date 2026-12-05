import SwiftUI
import DexCore

struct TalismanView: View {
    @EnvironmentObject var model: AppModel
    private struct EditorRequest: Identifiable {
        let id = UUID()
        let talisman: Talisman?
    }
    @State private var editor: EditorRequest?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) { Text("我的护石").font(DexStyle.title); Text("\(model.state.talismans.count) 颗护石 · 用于工作台与自动配装").font(DexStyle.secondary).foregroundStyle(.secondary) }
                Spacer()
                if model.game == .sunbreak {
                    Button("导入 CSV…") { model.importTalismans() }
                    Button("导出 CSV…") { model.exportTalismans() }.disabled(model.state.talismans.isEmpty)
                    Button { edit(nil) } label: { Label("添加护石", systemImage: "plus") }.buttonStyle(.borderedProminent)
                } else { Button("从护石图鉴添加") { model.section = Category.charms.rawValue }.buttonStyle(.borderedProminent) }
            }.font(DexStyle.secondary).padding(28)
            Divider()
            if let form = model.session.talismanForm {
                HStack {
                    Text("未保存的护石：" + form.name).font(DexStyle.secondary)
                    Spacer()
                    Button("继续编辑") { editor = EditorRequest(talisman: model.state.talismans.first { $0.id == form.existingID }) }
                }.padding(.horizontal, 28).padding(.vertical, 14).background(DexStyle.accent.opacity(0.08))
            }
            if model.state.talismans.isEmpty {
                EmptyPanel(title: "添加你的第一颗护石", symbol: "seal", description: model.game == .sunbreak ? "录入实际持有的技能与插槽，或导入原版 MyTalisman.csv，即可参与配装。" : "从本作护石图鉴选择已制作的护石，即可参与配装。")
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                    ForEach(model.state.talismans) { talisman in
                        HStack(spacing: 18) {
                            Image(systemName: "seal.fill").font(.system(size: 30)).foregroundStyle(.tint).frame(width: 50)
                            VStack(alignment: .leading, spacing: 8) { Text(talisman.name).font(DexStyle.body.weight(.semibold)); Text(talismanLabel(talisman, catalog: model.catalog)).font(DexStyle.secondary).foregroundStyle(.secondary) }
                            Spacer()
                            Button("装备") { model.draft.talismanID = talisman.id; model.sanitizeDraft(); model.section = "builder" }.buttonStyle(.bordered)
                            if model.game == .sunbreak { Button("编辑") { edit(talisman) }.buttonStyle(.bordered) }
                            Button { model.deleteTalisman(talisman.id) } label: { Image(systemName: "trash") }.buttonStyle(.plain).help("删除护石")
                        }.padding(20).dexCard().accessibilityElement(children: .contain)
                    }
                    }.padding(28).frame(maxWidth: 1200).frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            Text(model.game == .sunbreak ? "支持原版 8 列 CSV，自动校验技能与插槽并跳过重复护石。" : "护石随游戏分别保存。当前收录固定制作护石；荒野随机护石尚未纳入。").font(DexStyle.caption).foregroundStyle(.secondary).padding(22)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(DexStyle.canvas)
            .sheet(item: $editor) { TalismanEditor(existing: $0.talisman).environmentObject(model) }
    }
    private func edit(_ talisman: Talisman?) {
        if model.session.talismanForm == nil || model.talismanForm.existingID != talisman?.id { model.talismanForm = TalismanForm(existing: talisman) }
        editor = EditorRequest(talisman: talisman)
    }
}

struct TalismanEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    let existing: Talisman?
    private var name: String { model.talismanForm.name }
    private var skillA: Int { model.talismanForm.skillA }
    private var skillB: Int { model.talismanForm.skillB }
    private var levelA: Int { model.talismanForm.levelA }
    private var levelB: Int { model.talismanForm.levelB }
    private var slotA: Int { model.talismanForm.slotA }
    private var slotB: Int { model.talismanForm.slotB }
    private var slotC: Int { model.talismanForm.slotC }
    private var skills: [Skill] { model.catalog?.equipment.skills ?? [] }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(existing == nil ? "添加护石" : "编辑护石").font(DexStyle.heading)
            TextField("护石名称", text: $model.talismanForm.name).textFieldStyle(.roundedBorder)
            skillRow("技能一", id: $model.talismanForm.skillA, level: $model.talismanForm.levelA)
            skillRow("技能二", id: $model.talismanForm.skillB, level: $model.talismanForm.levelB)
            HStack {
                Text("插槽").frame(width: 50, alignment: .leading)
                slotPicker("插槽一", value: $model.talismanForm.slotA); slotPicker("插槽二", value: $model.talismanForm.slotB); slotPicker("插槽三", value: $model.talismanForm.slotC)
            }
            Text("请按游戏中实际持有的护石填写。技能等级不能超过技能上限，空技能不计入配装。").font(DexStyle.secondary).foregroundStyle(.secondary)
            HStack { Text("未保存内容会自动保留，可稍后继续。").font(DexStyle.caption).foregroundStyle(.secondary); Spacer(); Button("稍后继续") { dismiss() }.keyboardShortcut(.cancelAction); Button("保存") { save() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (skillA > 0 && skillA == skillB)) }
        }.font(DexStyle.body).controlSize(.large).padding(30).frame(width: 620)
            .onChange(of: skillA) { _, value in model.talismanForm.levelA = value < 0 ? 0 : min(max(1,levelA),skills.first { $0.id == value }?.maxLevel ?? 1) }
            .onChange(of: skillB) { _, value in model.talismanForm.levelB = value < 0 ? 0 : min(max(1,levelB),skills.first { $0.id == value }?.maxLevel ?? 1) }
    }
    private func skillRow(_ label: String, id: Binding<Int>, level: Binding<Int>) -> some View {
        HStack {
            Picker(label, selection: id) { Text("无").tag(-1); ForEach(skills) { Text($0.name).tag($0.id) } }
            let maximum = skills.first { $0.id == id.wrappedValue }?.maxLevel ?? 1
            Stepper(value: level, in: (id.wrappedValue > 0 ? 1 : 0)...max(id.wrappedValue > 0 ? maximum : 0,0)) { Text("Lv.\(level.wrappedValue)").frame(width: 40) }.fixedSize().disabled(id.wrappedValue < 0)
        }
    }
    private func slotPicker(_ name: String, value: Binding<Int>) -> some View { Picker(name, selection: value) { Text("无").tag(0); ForEach(1...4, id: \.self) { Text("\($0) 级").tag($0) } }.labelsHidden() }
    private func save() {
        var selected: [Int:Int] = [:]
        if skillA > 0 { selected[skillA] = levelA }
        if skillB > 0 { selected[skillB] = levelB }
        let talisman = Talisman(id: existing?.id ?? UUID(), name: name, slots: [slotA,slotB,slotC], skills: selected)
        if let index = model.state.talismans.firstIndex(where: { $0.id == talisman.id }) { model.state.talismans[index] = talisman }
        else { model.state.talismans.append(talisman) }
        model.sanitizeDraft(); model.persist(); model.session.talismanForm = nil; dismiss()
    }
}
