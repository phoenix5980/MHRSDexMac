import SwiftUI
import DexCore

struct AnomalyOverviewView: View {
    @EnvironmentObject var model: AppModel
    @FocusState private var searchFocused: Bool
    private let accent = DexStyle.accent

    var body: some View {
        let materials = model.anomalyMaterials
        let monsterCount = Set(materials.flatMap { $0.monsters.map(\.id) }).count
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Text("怪异素材总览").font(DexStyle.title)
                    Spacer()
                    Text("\(materials.count) 种素材 · \(monsterCount) 种怪物").font(DexStyle.secondary).foregroundStyle(.secondary)
                }
                HStack(spacing: 16) {
                    Picker("任务类型", selection: $model.anomalyOverview.kind) {
                        ForEach(AnomalyMaterialDrop.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 440).accessibilityLabel("素材总览任务类型")
                    Spacer(minLength: 0)
                    Picker("获取方式", selection: $model.anomalyOverview.method) {
                        ForEach(AnomalyMethodFilter.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.frame(width: 265)
                }
                if model.anomalyOverview.kind == .investigation {
                    HStack(spacing: 12) {
                        Toggle("限定讨究等级", isOn: $model.anomalyOverview.useLevel)
                        Text("Lv.").foregroundStyle(.secondary)
                        TextField("1–300", value: $model.anomalyOverview.level, format: .number.grouping(.never))
                            .textFieldStyle(.roundedBorder).frame(width: 74).multilineTextAlignment(.trailing)
                            .accessibilityLabel("讨究等级").disabled(!model.anomalyOverview.useLevel)
                        Stepper("讨究等级", value: $model.anomalyOverview.level, in: 1...300).labelsHidden()
                            .fixedSize().disabled(!model.anomalyOverview.useLevel)
                        Spacer()
                        Text(model.anomalyOverview.useLevel ? "仅显示 Lv.\(model.anomalyOverview.level) 能获得的素材" : "显示全部讨究等级")
                            .font(DexStyle.caption).foregroundStyle(.secondary)
                    }.font(DexStyle.secondary)
                }
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索素材或怪物，可组合关键词", text: $model.anomalyOverview.query)
                        .textFieldStyle(.plain).focused($searchFocused).accessibilityLabel("搜索怪异素材或怪物")
                    if !model.anomalyOverview.query.isEmpty {
                        Button { model.anomalyOverview.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain).accessibilityLabel("清空总览搜索")
                    }
                }.font(DexStyle.body).padding(12).background(DexStyle.surface, in: RoundedRectangle(cornerRadius: 11))
                Text("等级指任务等级。剥取／部位破坏与追加报酬分开显示；高等级任务仍可能给出低阶素材。点击名称可查看详情。")
                    .font(DexStyle.caption).foregroundStyle(.secondary)
            }.padding(26)
            Divider()
            if materials.isEmpty {
                EmptyPanel(title: "没有符合条件的素材", symbol: "line.3.horizontal.decrease.circle", description: "试试其他等级、任务类型或关键词，也可以用工具栏清空本页。")
            } else {
                ScrollView {
                    LazyVStack(spacing: 20) {
                        ForEach(materials) { material in materialCard(material) }
                        Link("掉落数据：MHRice", destination: URL(string: "https://mhrise.mhrice.info/monster.html")!).font(DexStyle.caption)
                    }.padding(26)
                }
            }
        }.background(DexStyle.canvas)
            .background { Button("") { searchFocused = true }.keyboardShortcut("f", modifiers: .command).hidden() }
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
