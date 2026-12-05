import SwiftUI
import AppKit
import DexCore

private let accent = DexStyle.accent

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var library: GameLibrary
    @State private var choosingGame = false
    private let primary: [Category] = [.weapons,.armor,.skills,.decorations]
    private let hunting: [Category] = [.monsters,.items,.quests,.locations]
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 0) {
                Button { choosingGame.toggle() } label: { HStack(spacing: 10) {
                    Image(systemName: model.game.symbol).font(.system(size: 27)).foregroundStyle(accent)
                        .frame(width: 42, height: 42).background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 5) { Text(model.game.logo).font(.system(size: 20, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.8); Text(model.game.subtitle).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 0); Image(systemName: "chevron.down").font(.caption).foregroundStyle(.secondary)
                }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("切换游戏：" + model.game.title).help("切换崛起／曙光、世界／冰原和荒野")
                    .padding(.horizontal, 18).padding(.vertical, 24)
                    .popover(isPresented: $choosingGame, arrowEdge: .leading) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("选择游戏").font(DexStyle.heading).padding(.horizontal, 10)
                            ForEach(Game.allCases) { game in
                                Button { choosingGame = false; library.select(game) } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: game.symbol).font(.system(size: 24)).foregroundStyle(accent).frame(width: 32)
                                        VStack(alignment: .leading, spacing: 4) { Text(game.title).font(DexStyle.body.weight(.medium)); Text(game.subtitle).font(DexStyle.caption).foregroundStyle(.secondary) }
                                        Spacer(); if game == model.game { Image(systemName: "checkmark.circle.fill").foregroundStyle(accent) }
                                    }.padding(12).contentShape(Rectangle()).background(game == model.game ? accent.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 12))
                                }.buttonStyle(.plain)
                            }
                            Text("各作的猎装与收藏分别保存").font(DexStyle.caption).foregroundStyle(.secondary).padding(.horizontal, 10)
                        }.padding(16).frame(width: 320)
                    }
                List(selection: $model.section) {
                    Section("装备图鉴") { ForEach(primary.filter { model.catalog?.availableCategories.contains($0) == true }) { sidebarRow($0) } }
                    Section("狩猎资料") {
                        ForEach(hunting.filter { model.catalog?.availableCategories.contains($0) == true }) { sidebarRow($0) }
                        if model.game == .sunbreak { Label("怪异素材总览", systemImage: "square.grid.2x2").tag("anomaly") }
                    }
                    Section("我的猎装") {
                        Label("配装工作台", systemImage: "person.crop.rectangle.stack").tag("builder")
                        Label("自动配装", systemImage: "sparkle.magnifyingglass").tag("solver")
                        Label("我的护石", systemImage: "seal").tag("talismans")
                        Label("伤害计算器", systemImage: "function").tag("damage")
                        Label("收藏", systemImage: "star").tag("favorites")
                    }
                    Section("更多资料") { ForEach((model.catalog?.availableCategories ?? []).filter { !primary.contains($0) && !hunting.contains($0) }) { sidebarRow($0) } }
                }.listStyle(.sidebar).font(.system(size: 16, weight: .medium))
                    .environment(\.defaultMinListRowHeight, 38)
                VStack(alignment: .leading, spacing: 6) {
                    Label("离线数据库", systemImage: "checkmark.circle.fill").font(DexStyle.caption.weight(.medium)).foregroundStyle(accent)
                    Text(model.catalog?.sourceLabel ?? model.game.title).font(DexStyle.caption).foregroundStyle(.secondary)
                }.padding(18)
            }.navigationSplitViewColumnWidth(min: 225, ideal: 240, max: 270)
        } detail: {
            VStack(spacing: 0) {
                if model.catalog == nil {
                    EmptyPanel(title: "无法载入数据库", symbol: "externaldrive.badge.exclamationmark", description: model.error ?? "应用资源尚未就绪。")
                } else if model.category != nil { CatalogView() }
                else if model.section == "builder" { BuilderView() }
                else if model.section == "solver" { SolverView() }
                else if model.section == "talismans" { TalismanView() }
                else if model.section == "damage" { DamageView() }
                else if model.section == "anomaly" { AnomalyOverviewView() }
                else { FavoritesView() }
                if let error = model.error {
                    message(error, symbol: "exclamationmark.triangle", color: .red) { model.error = nil }
                } else if let notice = model.notice {
                    message(notice, symbol: "checkmark.circle", color: accent) { model.notice = nil }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .navigationTitle(model.category?.title ?? ["builder":"配装工作台","solver":"自动配装","talismans":"我的护石","favorites":"收藏","damage":"伤害计算器","anomaly":"怪异素材总览"][model.section] ?? "MH Dex Mac")
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    HStack(spacing: 4) {
                        Button { model.resetCurrentPage() } label: { Label("清空本页", systemImage: "arrow.counterclockwise") }
                            .help("重置本页输入；已保存的配装、护石和收藏保留。清空前自动备份。")
                        Menu {
                            Button("清空当前游戏的所有页面") { library.resetPages(allGames: false) }
                            Button("清空三作的所有页面") { library.resetPages(allGames: true) }
                        } label: { Image(systemName: "chevron.down") }
                        .help("清空范围")
                    }
                }
                ToolbarItem(placement: .automatic) {
                    Menu {
                        ForEach(languages.indices, id: \.self) { index in
                            Button { model.setLanguage(index) } label: { if model.state.language == index { Label(languages[index], systemImage: "checkmark") } else { Text(languages[index]) } }
                        }
                    } label: { Label(languages[safe: model.state.language] ?? "简体中文", systemImage: "globe") }
                    .help("切换数据库名称与说明的语言")
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
    }
    private func sidebarRow(_ category: Category) -> some View {
        HStack {
            Label(category.title, systemImage: category.symbol)
            Spacer(minLength: 2)
            Text("\(model.catalog?.all(category).count ?? 0)").font(.system(size: 12, design: .rounded)).monospacedDigit().foregroundStyle(.secondary)
        }.tag(category.rawValue)
    }
    private func message(_ text: String, symbol: String, color: Color, dismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 10) { Image(systemName: symbol).foregroundStyle(color); Text(text).font(DexStyle.secondary); Spacer(); Button(action: dismiss) { Image(systemName: "xmark") }.buttonStyle(.plain).accessibilityLabel("关闭提示") }.padding(.horizontal, 20).padding(.vertical, 14).background(color.opacity(0.08))
    }
}

struct CatalogView: View {
    @EnvironmentObject var model: AppModel
    @FocusState private var searchFocused: Bool
    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索名称 / 英文 / 编号", text: $model.query).font(.system(size: 16)).textFieldStyle(.plain).focused($searchFocused).accessibilityLabel("搜索图鉴")
                        if !model.query.isEmpty { Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }.buttonStyle(.plain).accessibilityLabel("清空搜索") }
                    }.padding(12).background(.background, in: RoundedRectangle(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).stroke(DexStyle.border))
                    filters
                    HStack { Text("\(model.filteredEntries.count) 个条目").font(DexStyle.caption).foregroundStyle(.secondary); Spacer(); Toggle(isOn: $model.favoritesOnly) { Image(systemName: model.favoritesOnly ? "star.fill" : "star") }.toggleStyle(.button).help("仅显示收藏") }
                }.padding(16)
                Divider()
                if model.filteredEntries.isEmpty {
                    EmptyPanel(title: "没有匹配条目", symbol: "magnifyingglass", description: "试试其他名称，或清除筛选条件。")
                } else {
                    List(model.filteredEntries, selection: $model.selectedID) { entry in
                        HStack(spacing: 11) {
                            AssetImage(url: model.catalog?.imageURL(entry, icon: true), fallback: entry.reference.category.symbol).frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 6) { Text(entry.name).font(.system(size: 17, weight: .medium)).lineLimit(2); Text(entry.subtitle).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(2) }
                            Spacer(minLength: 0)
                            if model.state.favorites.contains(entry.reference.key) { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.orange) }
                        }.padding(.vertical, 10).tag(entry.id)
                    }.listStyle(.inset)
                }
            }.frame(minWidth: 300, idealWidth: 325, maxWidth: 355)
            Group {
                if let entry = model.selected, let detail = model.detail { DetailView(entry: entry, detail: detail).id(entry.reference) }
                else { EmptyPanel(title: "选择一个条目", symbol: model.category?.symbol ?? "book", description: "查看详细参数、素材来源与关联资料。") }
            }.frame(minWidth: 550, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: model.selectedID) { _, _ in model.loadDetail() }
        .onChange(of: model.filteredEntries.map(\.id)) { _, ids in if !ids.contains(model.selectedID ?? -999) { model.selectedID = ids.first; model.loadDetail() } }
        .background { Button("") { searchFocused = true }.keyboardShortcut("f", modifiers: .command).hidden() }
    }
    @ViewBuilder private var filters: some View {
        VStack(spacing: 8) {
            if model.category == .weapons {
                Picker("武器类型", selection: $model.typeFilter) { ForEach(weaponTypes.indices, id: \.self) { Text(weaponTypes[$0]).tag($0) } }.labelsHidden()
            }
            if model.category == .armor {
                HStack(spacing: 8) {
                    Picker("防具部位", selection: $model.typeFilter) { ForEach(armorParts.indices, id: \.self) { Text(armorParts[$0]).tag($0) } }.labelsHidden()
                    Picker("防具等级", selection: $model.rankFilter) { ForEach(rankNames.indices, id: \.self) { Text(rankNames[$0]).tag($0) } }.labelsHidden()
                }
            }
            if [.weapons,.armor,.items,.buddyWeapons,.buddyArmor].contains(model.category) {
                Picker("稀有度", selection: $model.rarityFilter) { Text("全部稀有度").tag(0); ForEach(1...12, id: \.self) { Text("R\($0)").tag($0) } }.labelsHidden()
            }
        }.font(DexStyle.secondary).controlSize(.large)
    }
}

struct AssetImage: View {
    var url: URL?
    var fallback: String
    private static let cache = NSCache<NSString, NSImage>()
    private var image: NSImage? {
        guard let url else { return nil }
        if let found = Self.cache.object(forKey: url.path as NSString) { return found }
        guard let image = NSImage(contentsOf: url) else { return nil }
        Self.cache.setObject(image, forKey: url.path as NSString)
        return image
    }
    var body: some View {
        if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFit() }
        else { Image(systemName: fallback).resizable().scaledToFit().padding(8).foregroundStyle(.secondary.opacity(0.55)) }
    }
}

struct DetailView: View {
    @EnvironmentObject var model: AppModel
    let entry: Entry
    let detail: EntryDetail
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .top, spacing: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(entry.reference.category.title + "  /  #\(entry.id)").font(DexStyle.caption.weight(.semibold)).tracking(0.7).foregroundStyle(accent)
                        Text(entry.name).font(DexStyle.title).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        if entry.english != entry.name { Text(entry.english).font(DexStyle.secondary).foregroundStyle(.secondary).textSelection(.enabled) }
                        HStack {
                            Button { model.toggleFavorite(entry.reference) } label: { Label(model.state.favorites.contains(entry.reference.key) ? "已收藏" : "收藏", systemImage: model.state.favorites.contains(entry.reference.key) ? "star.fill" : "star") }
                            if [.weapons,.armor,.charms].contains(entry.reference.category) { Button("加入配装") { model.equip(entry) }.buttonStyle(.borderedProminent) }
                            if entry.reference.category == .weapons { Button("计算伤害") { model.useDamageWeapon(entry); model.section = "damage" } }
                        }.font(DexStyle.secondary).padding(.top, 5)
                        if entry.reference.category == .armor && model.game == .sunbreak { Picker("外观", selection: $model.session.femaleArtwork) { Text("男性").tag(false); Text("女性").tag(true) }.pickerStyle(.segmented).frame(width: 180) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if model.catalog?.imageURL(entry, female: model.session.femaleArtwork) != nil {
                        AssetImage(url: model.catalog?.imageURL(entry, female: model.session.femaleArtwork), fallback: entry.reference.category.symbol)
                            .frame(width: artworkSize.width, height: artworkSize.height)
                            .padding(14).background(artworkBackground, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(DexStyle.border))
                    }
                }
                if !detail.description.isEmpty { Text(detail.description).font(DexStyle.body).lineSpacing(6).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(20).background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 14)) }
                if let effect = detail.dangoEffect { DangoEffectsView(effect: effect) }
                if let unlock = detail.decorationUnlock { DecorationUnlockView(unlock: unlock) }
                if !detail.stats.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), alignment: .leading)], alignment: .leading, spacing: 24) {
                        ForEach(detail.stats.indices, id: \.self) { i in VStack(alignment: .leading, spacing: 8) { Text(detail.stats[i].0).font(DexStyle.secondary).foregroundStyle(.secondary); Text(detail.stats[i].1).font(.system(size: 21, weight: .semibold, design: .rounded)).textSelection(.enabled) } }
                    }.padding(22).dexCard()
                }
                if let effect = detail.skillEffect { SkillEffectsView(effect: effect) }
                if entry.reference.category == .weapons && entry.fields.int("Wpn_Type_ID") < 12 { SharpnessBar(raw: entry.fields.text("Sharp"), imported: entry.fields.text("SharpValues")) }
                ForEach(detail.sections) { section in DetailTable(section: section) }
                if detail.sections.isEmpty && detail.description.isEmpty { Text("该条目的基础参数见上方。").font(DexStyle.secondary).foregroundStyle(.secondary) }
                VStack(alignment: .leading, spacing: 8) {
                    Link("数据来源：" + (model.catalog?.sourceLabel ?? ""), destination: model.game.dataURL)
                    if let notes = model.catalog?.metadata["notes"] { Text(notes).foregroundStyle(.secondary) }
                }.font(DexStyle.caption).padding(.top, 8)
            }.padding(30).frame(maxWidth: 1100, alignment: .leading).frame(maxWidth: .infinity, alignment: .top)
        }.background(DexStyle.canvas)
    }
    private var artworkSize: CGSize {
        if model.game != .sunbreak { return CGSize(width: 52, height: 58) }
        switch entry.reference.category {
        case .armor: return CGSize(width: 138, height: 182)
        case .weapons, .buddyWeapons, .buddyArmor: return CGSize(width: 150, height: 136)
        case .monsters: return CGSize(width: 148, height: 136)
        case .locations: return CGSize(width: 160, height: 140)
        default: return CGSize(width: 68, height: 68)
        }
    }
    private var artworkBackground: Color {
        if model.game != .sunbreak { return DexStyle.surface }
        switch entry.reference.category {
        case .armor, .weapons, .buddyWeapons, .buddyArmor: return .black
        default: return .white.opacity(0.96)
        }
    }
}

struct DetailTable: View {
    @EnvironmentObject var model: AppModel
    var section: DetailSection
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) { Text(section.title).font(DexStyle.heading); Text("\(section.rows.count)").font(DexStyle.caption.weight(.medium)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 3).background(DexStyle.surface, in: Capsule()); Spacer() }
            VStack(spacing: 0) {
                row(section.columns, header: true).padding(.horizontal, 16).padding(.vertical, 12).background(DexStyle.surface)
                LazyVStack(spacing: 0) {
                    ForEach(section.rows) { item in
                        Group {
                            if let target = item.target, model.catalog?.entry(target) != nil {
                                Button { model.navigate(target) } label: { row(item.cells, link: true).padding(.horizontal, 16).padding(.vertical, 14).contentShape(Rectangle()) }.buttonStyle(.plain)
                            } else { row(item.cells).padding(.horizontal, 16).padding(.vertical, 14).textSelection(.enabled) }
                        }
                        Divider().padding(.horizontal, 10)
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(DexStyle.border))
            if let note = section.note { Text(note).font(DexStyle.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if let source = section.sourceURL { Link("掉落数据：MHRice", destination: source).font(DexStyle.caption) }
        }
    }
    private func row(_ cells: [String], header: Bool = false, link: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(cells.indices, id: \.self) { i in
                Text(cells[i]).font(header ? DexStyle.caption.weight(.semibold) : .system(size: 16))
                    .foregroundStyle(link && i == 0 ? accent : header ? Color.secondary : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SharpnessBar: View {
    let raw: String
    var imported: String = ""
    private var values: [Double] {
        if let values = try? JSONDecoder().decode([Double].self, from: Data(imported.utf8)), values.count == 7 { return values }
        guard raw.count == 14 else { return [] }
        let chars = Array(raw)
        return stride(from: 0, to: 14, by: 2).map { Double(String(chars[$0...($0 + 1)])) ?? 0 }.reversed()
    }
    private let colors: [Color] = [.red,.orange,.yellow,.green,.blue,.white,.purple]
    var body: some View {
        if values.reduce(0,+) > 0 {
            VStack(alignment: .leading, spacing: 8) {
                Text("基础锋利度").font(DexStyle.secondary).foregroundStyle(.secondary)
                GeometryReader { proxy in HStack(spacing: 0) { ForEach(values.indices, id: \.self) { i in colors[i].frame(width: proxy.size.width * values[i] / values.reduce(0,+)) } } }.frame(height: 12).clipShape(Capsule()).overlay(Capsule().stroke(.gray.opacity(0.3)))
            }
        }
    }
}

struct FavoritesView: View {
    @EnvironmentObject var model: AppModel
    private var entries: [Entry] { Category.allCases.flatMap { model.catalog?.all($0) ?? [] }.filter { model.state.favorites.contains($0.reference.key) } }
    var body: some View {
        if entries.isEmpty { EmptyPanel(title: "收藏常用资料", symbol: "star", description: "在条目详情点击“收藏”，即可在这里快速找到。") }
        else {
            List(entries, id: \.reference) { entry in
                HStack(spacing: 14) {
                    AssetImage(url: model.catalog?.imageURL(entry, icon: true), fallback: entry.reference.category.symbol).frame(width: 45, height: 45)
                    Button { model.navigate(entry.reference) } label: { VStack(alignment: .leading, spacing: 7) { Text(entry.name).font(DexStyle.body.weight(.medium)); Text(entry.reference.category.title + " · " + entry.subtitle).font(DexStyle.secondary).foregroundStyle(.secondary) } }.buttonStyle(.plain)
                    Spacer(); Button { model.toggleFavorite(entry.reference) } label: { Image(systemName: "star.fill").foregroundStyle(.orange) }.buttonStyle(.plain).help("取消收藏")
                }.padding(8)
            }.listStyle(.inset)
        }
    }
}
