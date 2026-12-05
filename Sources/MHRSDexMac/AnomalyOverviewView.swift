import SwiftUI
import DexCore

struct AnomalyOverviewView: View {
    @EnvironmentObject var model: AppModel
    @FocusState private var searchFocused: Bool
    private let accent = DexStyle.accent

    var body: some View {
        let materials = model.anomalyMaterials
        HSplitView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    searchField
                    Picker("任务类型", selection: $model.anomalyOverview.kind) {
                        ForEach(AnomalyMaterialDrop.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden().pickerStyle(.segmented).accessibilityLabel("素材总览任务类型")
                    Picker("获取方式", selection: $model.anomalyOverview.method) {
                        ForEach(AnomalyMethodFilter.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden()
                    if model.anomalyOverview.kind == .investigation {
                        Toggle("限定讨究等级", isOn: $model.anomalyOverview.useLevel)
                        HStack(spacing: 10) {
                            Text("Lv.").foregroundStyle(.secondary)
                            TextField("1–300", value: $model.anomalyOverview.level, format: .number.grouping(.never))
                                .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).accessibilityLabel("讨究等级")
                            Stepper("讨究等级", value: $model.anomalyOverview.level, in: 1...300).labelsHidden().fixedSize()
                        }.disabled(!model.anomalyOverview.useLevel)
                    }
                    Text("\(materials.count) 种素材 · \(Set(materials.flatMap { $0.monsters.map(\.id) }).count) 种怪物")
                        .font(DexStyle.caption).foregroundStyle(.secondary)
                }.font(DexStyle.secondary).padding(16)
                Divider()
                List(materials, selection: $model.anomalyOverview.selectedID) { material in
                    HStack(spacing: 11) {
                        AssetImage(url: model.catalog?.imageURL(material.item, icon: true), fallback: "cube").frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(material.item.name).font(.system(size: 17, weight: .medium)).lineLimit(2)
                            Text("\(material.monsters.count) 种怪物 · \(material.item.english)").font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }.padding(.vertical, 10).tag(material.id)
                }.listStyle(.inset)
            }.frame(minWidth: 300, idealWidth: 325, maxWidth: 355)
            Group {
                if let material = materials.first(where: { $0.id == model.anomalyOverview.selectedID }) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 28) {
                            HStack(alignment: .top, spacing: 20) {
                                VStack(alignment: .leading, spacing: 14) {
                                    Text("怪异素材  /  #\(material.id)").font(DexStyle.caption.weight(.semibold)).foregroundStyle(accent)
                                    Text(material.item.name).font(DexStyle.title).textSelection(.enabled)
                                    Text(material.item.english).font(DexStyle.secondary).foregroundStyle(.secondary)
                                }
                                Spacer()
                                AssetImage(url: model.catalog?.imageURL(material.item, icon: true), fallback: "cube").frame(width: 72, height: 72)
                            }
                            Button { model.navigate(material.item.reference) } label: { Label("查看用途与完整资料", systemImage: "cube") }
                            Text("\(model.anomalyOverview.kind.title) · \(model.anomalyOverview.useLevel && model.anomalyOverview.kind == .investigation ? "Lv.\(model.anomalyOverview.level)" : "全部等级") · \(model.anomalyOverview.method.title)")
                                .font(DexStyle.secondary).foregroundStyle(.secondary)
                            materialCard(material)
                            Text("等级指任务等级。高等级任务仍可能通过追加报酬给出低阶素材；当前表格只显示符合左侧筛选的来源。点击怪物名称查看详情。")
                                .font(DexStyle.caption).foregroundStyle(.secondary)
                            Link("掉落数据：MHRice", destination: URL(string: "https://mhrise.mhrice.info/monster.html")!).font(DexStyle.caption)
                        }.padding(30).frame(maxWidth: 1100, alignment: .leading)
                    }
                } else {
                    EmptyPanel(title: materials.isEmpty ? "没有符合条件的素材" : "选择一种素材", symbol: "cube", description: "在左侧按等级、任务类型或关键词筛选，查看对应怪物与获取方式。")
                }
            }.frame(minWidth: 550, maxWidth: .infinity, maxHeight: .infinity)
        }.background(DexStyle.canvas)
            .onAppear { reconcileSelection(materials.map(\.id)) }
            .onChange(of: materials.map(\.id)) { _, ids in reconcileSelection(ids) }
            .background { Button("") { searchFocused = true }.keyboardShortcut("f", modifiers: .command).hidden() }
    }

    private func reconcileSelection(_ ids: [Int]) {
        if !ids.contains(model.anomalyOverview.selectedID ?? -1) { model.anomalyOverview.selectedID = ids.first }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索素材 / 怪物", text: $model.anomalyOverview.query)
                .font(.system(size: 16)).textFieldStyle(.plain).focused($searchFocused).accessibilityLabel("搜索怪异素材或怪物")
            if !model.anomalyOverview.query.isEmpty {
                Button { model.anomalyOverview.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("清空总览搜索")
            }
        }.padding(12).background(.background, in: RoundedRectangle(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).stroke(DexStyle.border))
    }

    private func materialCard(_ material: AnomalyOverviewMaterial) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button { model.navigate(material.item.reference) } label: {
                    HStack(spacing: 12) {
                        AssetImage(url: model.catalog?.imageURL(material.item, icon: true), fallback: "cube").frame(width: 34, height: 34)
                        Text(material.item.name).font(DexStyle.heading).foregroundStyle(accent)
                    }
                }.buttonStyle(.plain)
                Spacer()
                Text("\(material.monsters.count) 种目标怪物").font(DexStyle.caption).foregroundStyle(.secondary)
            }.padding(18)
            HStack(spacing: 16) {
                Text("目标怪物").frame(maxWidth: .infinity, alignment: .leading)
                Text("剥取／部位破坏").frame(maxWidth: .infinity, alignment: .leading)
                Text("任务追加报酬").frame(maxWidth: .infinity, alignment: .leading)
            }.font(DexStyle.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 12).background(DexStyle.surface)
            ForEach(material.monsters) { source in
                HStack(alignment: .center, spacing: 16) {
                    Button { model.navigate(source.monster.reference) } label: {
                        HStack(spacing: 10) {
                            AssetImage(url: model.catalog?.imageURL(source.monster, icon: true), fallback: "pawprint").frame(width: 30, height: 30)
                            Text(source.monster.name).foregroundStyle(accent).fixedSize(horizontal: false, vertical: true)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                    Text(source.availability(.carve)).frame(maxWidth: .infinity, alignment: .leading)
                    Text(source.availability(.bonus)).frame(maxWidth: .infinity, alignment: .leading)
                }.font(.system(size: 16)).padding(.horizontal, 18).padding(.vertical, 14)
                if source.id != material.monsters.last?.id { Divider().padding(.horizontal, 18) }
            }
        }.dexCard()
    }
}
