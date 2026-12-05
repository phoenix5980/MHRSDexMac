import SwiftUI
import DexCore

struct ChooserRequest: Identifiable {
    let id = UUID()
    var title: String
    var category: Category
    var filter: (Entry) -> Bool = { _ in true }
    var choose: (Entry) -> Void
}

struct EntryChooser: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    let request: ChooserRequest
    private var queryBinding: Binding<String> { model.chooserQuery(model.section + ":" + request.title) }
    private var query: String { queryBinding.wrappedValue }
    private var entries: [Entry] {
        (model.catalog?.all(request.category) ?? []).filter { request.filter($0) && (query.isEmpty || ($0.name + " " + $0.english + " " + $0.subtitle).localizedCaseInsensitiveContains(query)) }
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack { Text(request.title).font(DexStyle.heading); Spacer(); Button("取消") { dismiss() }.keyboardShortcut(.cancelAction) }.padding(.horizontal, 22)
            TextField("搜索名称、技能或英文名", text: queryBinding).textFieldStyle(.roundedBorder).padding(.horizontal).accessibilityLabel("选择器搜索")
            List(entries) { entry in
                Button { request.choose(entry); dismiss() } label: {
                    HStack(spacing: 14) { AssetImage(url: model.catalog?.imageURL(entry, icon: true), fallback: request.category.symbol).frame(width: 44, height: 44); VStack(alignment: .leading, spacing: 6) { Text(entry.name).font(DexStyle.body.weight(.medium)); Text(entry.subtitle).font(DexStyle.secondary).foregroundStyle(.secondary) }; Spacer(); Image(systemName: "plus.circle").foregroundStyle(.tint) }.padding(.vertical, 9).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.listStyle(.inset)
            Text("\(entries.count) 个可选条目").font(DexStyle.caption).foregroundStyle(.secondary)
        }.font(DexStyle.body).controlSize(.large).padding(.vertical, 22).frame(width: 640, height: 620)
    }
}

struct BuilderView: View {
    @EnvironmentObject var model: AppModel
    @State private var chooser: ChooserRequest?
    private var slots: [SlotPosition] { guard let catalog = model.catalog else { return [] }; return BuildEngine.slots(model.draft, equipment: catalog.equipment, talismans: model.state.talismans) }
    private var mixedGender: Bool {
        let genders = Set(model.draft.armorIDs.compactMap { id in model.catalog?.equipment.armor.first { $0.id == id }?.gender }.filter { $0 != 3 })
        return genders.count > 1
    }
    var body: some View {
        HSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        VStack(alignment: .leading, spacing: 8) { Text("配装工作台").font(DexStyle.title); Text("搭配装备，实时查看技能与插槽。").font(DexStyle.secondary).foregroundStyle(.secondary) }
                        Spacer()
                        Button("新建") { model.draft = Loadout() }
                    }
                    HStack { TextField("配装名称", text: $model.draft.name).textFieldStyle(.roundedBorder); Button("保存配装") { model.saveBuild() }.buttonStyle(.borderedProminent).disabled(model.draft.name.trimmingCharacters(in: .whitespaces).isEmpty || mixedGender) }
                    VStack(spacing: 0) {
                        equipmentRow("武器", category: .weapons, id: model.draft.weaponID) {
                            chooser = ChooserRequest(title: "选择武器", category: .weapons, choose: { model.draft.weaponID = $0.id; model.sanitizeDraft() })
                        } clear: { model.draft.weaponID = 0; model.sanitizeDraft() }
                        ForEach(0..<5, id: \.self) { index in
                            Divider().padding(.horizontal)
                            equipmentRow(armorParts[index + 1], category: .armor, id: model.draft.armorIDs[index]) {
                                chooser = ChooserRequest(title: "选择\(armorParts[index + 1])防具", category: .armor, filter: { $0.fields.int("Part") == index + 1 }, choose: { model.draft.armorIDs[index] = $0.id; model.sanitizeDraft() })
                            } clear: { model.draft.armorIDs[index] = 0; model.sanitizeDraft() }
                        }
                    }.dexCard()
                    if mixedGender { Label("当前防具包含不同性别的专用装备，请调整后保存。", systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(DexStyle.secondary) }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("护石").font(DexStyle.heading)
                        Picker("选择护石", selection: Binding<UUID?>(get: { model.draft.talismanID }, set: { model.draft.talismanID = $0; model.sanitizeDraft() })) {
                            Text("不使用护石").tag(nil as UUID?)
                            ForEach(model.state.talismans) { talisman in Text(talisman.name + " · " + talismanLabel(talisman, catalog: model.catalog)).tag(Optional(talisman.id)) }
                        }.labelsHidden()
                        if model.state.talismans.isEmpty { Button("去添加或导入护石") { model.section = "talismans" }.buttonStyle(.link) }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { Text("装饰珠").font(DexStyle.heading); Spacer(); Text("\(slots.count) 个普通插槽").font(DexStyle.secondary).foregroundStyle(.secondary) }
                        if slots.isEmpty { Text("装备有插槽的武器、防具或护石后，可在这里镶嵌装饰珠。").font(DexStyle.secondary).foregroundStyle(.secondary) }
                        ForEach(slots) { position in
                            HStack {
                                Text(position.owner).font(DexStyle.secondary).foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
                                Text("\(position.size)").font(.system(size: 16, weight: .bold, design: .rounded)).frame(width: 32, height: 32).background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                                Button {
                                    chooser = ChooserRequest(title: "选择 \(position.owner) \(position.size) 级孔的装饰珠", category: .decorations, filter: { entry in
                                        guard let equipment = model.catalog?.equipment, let jewel = equipment.decorations.first(where: { $0.id == entry.id }) else { return false }
                                        return BuildEngine.accepts(jewel, at: position, equipment: equipment)
                                    }, choose: { model.draft.decorations[position.id] = $0.id })
                                } label: { HStack { Text(model.catalog?.name(.decorations, model.draft.decorations[position.id] ?? 0) == "—" ? "选择装饰珠" : model.catalog?.name(.decorations, model.draft.decorations[position.id] ?? 0) ?? "选择装饰珠"); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary) } }.buttonStyle(.bordered)
                                if model.draft.decorations[position.id] != nil { Button { model.draft.decorations.removeValue(forKey: position.id) } label: { Image(systemName: "xmark.circle") }.buttonStyle(.plain).help("卸下装饰珠") }
                            }
                        }
                    }
                    if !model.state.loadouts.isEmpty {
                        Divider()
                        Text("已保存配装").font(DexStyle.heading)
                        ForEach(model.state.loadouts) { build in HStack { Button(build.name) { model.draft = build; model.sanitizeDraft() }.buttonStyle(.link); Spacer(); Button { model.deleteBuild(build.id) } label: { Image(systemName: "trash") }.buttonStyle(.plain).help("删除保存的配装") } }
                    }
                }.padding(28).frame(maxWidth: 850, alignment: .leading).frame(maxWidth: .infinity, alignment: .top)
            }.frame(minWidth: 500, idealWidth: 620).background(DexStyle.canvas)
            BuildSummary(build: model.draft).frame(minWidth: 330, idealWidth: 370, maxWidth: 420)
        }.sheet(item: $chooser) { EntryChooser(request: $0).environmentObject(model) }
    }
    private func equipmentRow(_ label: String, category: Category, id: Int, choose: @escaping () -> Void, clear: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Text(label).font(DexStyle.secondary).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
            if let entry = model.catalog?.entry(EntryRef(category,id)) {
                AssetImage(url: model.catalog?.imageURL(entry, icon: true), fallback: category.symbol).frame(width: 46, height: 52)
                VStack(alignment: .leading, spacing: 7) { Button(entry.name, action: choose).buttonStyle(.plain).font(DexStyle.body.weight(.medium)); if category == .weapons { Text(entry.elementSummary).font(DexStyle.secondary).foregroundStyle(DexStyle.accent) }; Text(entry.slots.isEmpty ? "无普通插槽" : "插槽 " + entry.slots.map(String.init).joined(separator: " · ")).font(DexStyle.secondary).foregroundStyle(.secondary) }
                Spacer(); Button(action: clear) { Image(systemName: "xmark.circle").foregroundStyle(.secondary) }.buttonStyle(.plain).help("卸下\(label)")
            } else { Button("选择\(label)", action: choose).buttonStyle(.plain).foregroundStyle(.tint); Spacer(); Image(systemName: "plus.circle").foregroundStyle(.tertiary).onTapGesture(perform: choose) }
        }.frame(minHeight: 58).padding(16)
    }
}

func talismanLabel(_ talisman: Talisman, catalog: Catalog?) -> String {
    let skillText = talisman.skills.keys.sorted().map { "\(catalog?.name(.skills, $0) ?? "技能") \(talisman.skills[$0]!)" }.joined(separator: " / ")
    return skillText + (talisman.slots.isEmpty ? "" : " · 孔 " + talisman.slots.map(String.init).joined(separator: "-"))
}

struct BuildSummary: View {
    @EnvironmentObject var model: AppModel
    let build: Loadout
    private var skills: [Int: Int] { guard let catalog = model.catalog else { return [:] }; return BuildEngine.skills(build, equipment: catalog.equipment, talismans: model.state.talismans) }
    private var armor: [Entry] { build.armorIDs.compactMap { model.catalog?.entry(EntryRef(.armor,$0)) } }
    private var weaponDefense: Int { model.catalog?.entry(EntryRef(.weapons,build.weaponID))?.fields.int("Def") ?? 0 }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Label("配装概览", systemImage: "shield.lefthalf.filled").font(DexStyle.heading).foregroundStyle(DexStyle.accent)
                HStack(alignment: .firstTextBaseline) { Text("\(armor.reduce(weaponDefense) { $0 + $1.fields.int("MaxDef") })").font(.system(size: 42, weight: .bold, design: .rounded)); Text("强化后防御").font(DexStyle.caption).foregroundStyle(.secondary) }
                HStack {
                    ForEach([("火","Res_Fire"),("水","Res_Water"),("雷","Res_Thunder"),("冰","Res_Ice"),("龙","Res_Dragon")], id: \.0) { element in VStack(spacing: 8) { Text(element.0).font(DexStyle.secondary).foregroundStyle(.secondary); Text("\(armor.reduce(0) { $0 + $1.fields.int(element.1) })").font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit() }.frame(maxWidth: .infinity) }
                }
                Divider()
                Text(model.game == .sunbreak ? "基础技能合计" : "技能合计（含达成套装）").font(DexStyle.heading)
                if skills.isEmpty { Text("选择防具、护石或装饰珠后，技能会显示在这里。").font(DexStyle.secondary).foregroundStyle(.secondary) }
                ForEach(skills.keys.sorted(), id: \.self) { id in
                    let raw = skills[id] ?? 0
                    let cap = model.catalog?.equipment.skills.first { $0.id == id }?.maxLevel ?? raw
                    VStack(alignment: .leading, spacing: 7) {
                        HStack { Button(model.catalog?.name(.skills,id) ?? "技能") { model.navigate(EntryRef(.skills,id)) }.font(DexStyle.body).buttonStyle(.plain); Spacer(); Text("\(min(raw,cap)) / \(cap)").font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(raw >= cap ? DexStyle.accent : .secondary) }
                        HStack(spacing: 4) { ForEach(0..<max(cap,1), id: \.self) { i in RoundedRectangle(cornerRadius: 3).fill(i < raw ? DexStyle.accent : Color.primary.opacity(0.08)).frame(height: 7) } }
                        if raw > cap { Text("超出上限 \(raw - cap) 级").font(DexStyle.caption).foregroundStyle(.secondary) }
                    }
                }
                Text(model.game == .sunbreak ? "基础技能为装备、护石和装饰珠直接合计。不计怪异炼化、条件触发与特殊技能联动。" : "合计装备、护石、装饰珠技能及达到件数的套装效果。防御与耐性显示装备基础值；技能的条件增益和数值变化需另行确认。").font(DexStyle.caption).foregroundStyle(.secondary).lineSpacing(5)
            }.padding(28)
        }.background(DexStyle.surface)
    }
}
