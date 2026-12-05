import Foundation

public final class Catalog {
    public let database: Database
    public let resourceURL: URL
    public let language: Int
    public let game: Game
    public private(set) var metadata: [String: String] = [:]
    public private(set) var entries: [Category: [Entry]] = [:]
    public private(set) var equipment: EquipmentSnapshot!
    private var imageIndex: [String: String] = [:]
    private var lookup: [EntryRef: Entry] = [:]
    private var anomalyMaterials: [AnomalyMaterialDrop] = []
    private var decorationUnlocks: [EntryRef: DecorationUnlock] = [:]

    public init(resourceURL: URL, language: Int = 1, game: Game = .sunbreak) throws {
        self.resourceURL = resourceURL
        self.game = game
        self.language = (0...8).contains(language) ? language : 1
        database = try Database(url: resourceURL.appendingPathComponent(game == .sunbreak ? "mhrs.sqlite" : "\(game.rawValue).sqlite"))
        let data = try Data(contentsOf: resourceURL.appendingPathComponent("image-index.json"))
        imageIndex = try JSONDecoder().decode([String: String].self, from: data)
        if game != .sunbreak { try loadExternal(); return }
        anomalyMaterials = try AnomalyMaterialDrop.load(resourceURL: resourceURL)
        for category in Category.allCases {
            let rows = try load(category)
            entries[category] = rows.map { Entry(reference: EntryRef(category, $0.int(category.prefix + "_ID")), fields: $0) }
            for entry in entries[category]! { lookup[entry.reference] = entry }
        }
        decorationUnlocks = try DecorationUnlock.load(resourceURL: resourceURL)
        let decorationRefs = Set((all(.decorations) + all(.rampageDecorations)).map(\.reference))
        guard Set(decorationUnlocks.keys) == decorationRefs,
              decorationUnlocks.values.allSatisfy({ unlock in
                  unlock.requirements.allSatisfy { $0.target.map { lookup[$0] != nil } ?? true }
              }) else { throw DexError("装饰珠解锁资料未完整匹配当前图鉴") }
        let armorSkills = try skillMap("DB_SklTreetoAmr", key: "Amr_ID")
        let decorationSkills = try skillMap("DB_SklTreetoDco", key: "Dco_ID")
        let armor = all(.armor).map { e in ArmorPiece(id: e.id, part: e.fields.int("Part"), gender: e.fields.int("MorF"), rank: e.fields.int("Rank"), defense: e.fields.int("MaxDef"), slots: e.slots, skills: armorSkills[e.id] ?? [:]) }
        let decorations = all(.decorations).map { e in Decoration(id: e.id, slot: e.fields.int("Slot"), skills: decorationSkills[e.id] ?? [e.fields.int("SklTree1_ID"): e.fields.int("SklTree1_Pt")]) }
        let skills = all(.skills).map { Skill(id: $0.id, name: $0.name, maxLevel: $0.fields.int("MaxLv")) }
        equipment = EquipmentSnapshot(armor: armor, decorations: decorations, skills: skills, weaponSlots: Dictionary(uniqueKeysWithValues: all(.weapons).map { ($0.id, $0.slots) }))
    }

    public func all(_ category: Category) -> [Entry] { entries[category] ?? [] }
    public func entry(_ reference: EntryRef) -> Entry? { lookup[reference] }
    public func name(_ category: Category, _ id: Int) -> String { entry(EntryRef(category, id))?.name ?? (id > 0 ? "#\(id)" : "—") }

    private func load(_ category: Category) throws -> [Row] {
        if category == .charms { return [] }
        let p = category.prefix, l = language
        if category == .recipes {
            return try database.query("SELECT A.*,N.Itm_Name_\(l) AS name,N.Itm_Name_0 AS english FROM DB_ItmtoCbo A JOIN ID_Itm_Name N ON A.ItmC_ID=N.Itm_ID ORDER BY A.Cbo_ID")
        }
        if category == .expeditions {
            return try database.query("SELECT A.Loc_ID*10+A.Rank_ID AS PaliTeam_ID,A.Loc_ID,A.Rank_ID,N.Loc_Name_\(l) || ' · ' || R.Rank_\(l) AS name,N.Loc_Name_0 AS english FROM DB_ItmtoPaliTeam A JOIN ID_Loc_Name N USING(Loc_ID) JOIN ID_Rank R USING(Rank_ID) GROUP BY A.Loc_ID,A.Rank_ID ORDER BY A.Loc_ID,A.Rank_ID")
        }
        let names = category == .melodies ? "ID_Wpn_HHSong_Name" : "ID_\(p)_Name"
        if [.monsters, .locations, .dango, .awards].contains(category) {
            return try database.query("SELECT *,\(p)_Name_\(l) AS name,\(p)_Name_0 AS english FROM \(names) WHERE \(p)_ID>0 ORDER BY \(p)_ID")
        }
        var suffix = ""
        if [.weapons, .armor, .decorations, .items, .buddyArmor, .buddyWeapons, .rampageSkills, .rampageDecorations].contains(category) { suffix += " AND A.Valid=1" }
        var rows = try database.query("SELECT A.*,N.\(p)_Name_\(l) AS name,N.\(p)_Name_0 AS english FROM DB_\(p) A JOIN \(names) N USING(\(p)_ID) WHERE A.\(p)_ID>0\(suffix) ORDER BY A.\(p)_ID")
        if category == .decorations {
            let names = try database.query("SELECT SklTree_ID,SklTree_Name_\(l) AS name FROM ID_SklTree_Name")
            let map = Dictionary(uniqueKeysWithValues: names.map { ($0.int("SklTree_ID"), $0.text("name")) })
            for i in rows.indices { rows[i]["summary"] = "\(map[rows[i].int("SklTree1_ID")] ?? "") Lv.\(rows[i].int("SklTree1_Pt"))" }
        }
        if category == .quests {
            let levels = try database.query("SELECT Qst_Lv_ID,Qst_Lv_\(l) AS name FROM ID_Qst_Lv")
            let map = Dictionary(uniqueKeysWithValues: levels.map { ($0.int("Qst_Lv_ID"), $0.text("name")) })
            for i in rows.indices { rows[i]["summary"] = "\(map[rows[i].int("Qst_Lv_ID")] ?? "") · \(rows[i].int("Time")) 分钟" }
        }
        return rows
    }

    private func skillMap(_ table: String, key: String) throws -> [Int: [Int: Int]] {
        var result: [Int: [Int: Int]] = [:]
        for row in try database.query("SELECT * FROM \(table)") { result[row.int(key), default: [:]][row.int("SklTree_ID"), default: 0] += row.int("Pt") }
        return result
    }

    public func imageURL(_ entry: Entry, female: Bool = false, icon: Bool = false) -> URL? {
        let f = entry.fields
        var keys: [String] = []
        // The shared classic equipment symbols identify type/part, never a different game's artwork.
        if game != .sunbreak {
            if entry.reference.category == .weapons { keys = [String(format: "common.Wpn_%02d%02d", f.int("Wpn_Type_ID"), min(entry.rarity, 10))] }
            if entry.reference.category == .armor { keys = [String(format: "common.Amr_%02d%02d", f.int("Part"), min(entry.rarity, 10))] }
            return keys.compactMap { imageIndex[$0] }.first.map { resourceURL.appendingPathComponent($0) }
        }
        switch entry.reference.category {
        case .weapons:
            let prefixes = ["", "G_Swd", "L_Swd", "S_Swd", "D_Bld", "Ham", "Hrn", "Lan", "G_Lan", "S_Axe", "C_Axe", "I_Gla", "L_Bg", "H_Bg", "Bow"]
            if icon { keys = [String(format: "common.Wpn_%02d%02d", f.int("Wpn_Type_ID"), min(entry.rarity, 10))] }
            else { keys = [String(format: "weapon.%@_%03d", prefixes[safe: f.int("Wpn_Type_ID")] ?? "", f.int("Tex"))] }
        case .armor:
            if icon { keys = [String(format: "common.Amr_%02d%02d", f.int("Part"), min(entry.rarity, 10))] }
            else { keys = [String(format: "armor%@.AmrImg_%03d_%@", female ? "F" : "M", f.int("Tex"), female ? "F" : "M")] }
        case .items, .decorations: keys = [String(format: "common.Itm_%03d_%02d", f.int("Icon"), f.int("Color"))]
        case .monsters: keys = [String(format: "common.Mon_B_%03d", entry.id), String(format: "common.Mon_S_%03d", entry.id)]
        case .skills: keys = [String(format: "common.SklTree_%02d", f.int("Color"))]
        case .buddyWeapons: keys = [String(format: "buddyWeapon.%@_Wpn_%03d", f.int("Part") == 21 ? "ota" : "otd", f.int("Tex"))]
        case .buddyArmor: keys = [String(format: "buddyArmor.%@_Amr_%03d", f.int("Part") < 20 ? "ota" : "otd", f.int("Tex"))]
        case .awards: keys = [String(format: "common.Awd_%02d", entry.id)]
        case .locations: keys = [String(format: "common.Loc_%02d_1", entry.id)]
        default: break
        }
        for key in keys { if let path = imageIndex[key] { return resourceURL.appendingPathComponent(path) } }
        return nil
    }

    public func rapidFireAmmo(weaponID: Int) throws -> [String: Bool] {
        guard game == .sunbreak else { return [:] }
        let rows = try database.query("SELECT N.Itm_Name_3 AS name,A.BGShot_4 FROM DB_Wpn_Ammo A JOIN ID_Itm_Name N USING(Itm_ID) WHERE Wpn_ID=? AND LoadQty>0", [String(weaponID)])
        return Dictionary(rows.map { ($0.text("name").filter { !$0.isWhitespace }, $0.int("BGShot_4") > 0) }, uniquingKeysWith: { a,_ in a })
    }

    public func bowCoatings(weaponID: Int) throws -> [Int] {
        guard game == .sunbreak else { return [] }
        let ids = [58:1,64:2,60:3,61:4,62:5,63:6,65:7]
        return try database.query("SELECT Itm_ID FROM DB_Wpn_Ammo WHERE Wpn_ID=? AND LoadQty>0", [String(weaponID)]).compactMap { ids[$0.int("Itm_ID")] }
    }

    public func detail(_ entry: Entry) throws -> EntryDetail {
        if game != .sunbreak { return try externalDetail(entry) }
        let category = entry.reference.category, f = entry.fields, id = String(entry.id), l = language
        var detail = EntryDetail()
        func stat(_ title: String, _ key: String, suffix: String = "") { if let value = f[key], !value.isEmpty { detail.stats.append((title, value + suffix)) } }
        func section(_ title: String, _ columns: [String], _ sql: String, _ params: [String] = [], transform: (Row) -> DetailRow) throws {
            let rows = try database.query(sql, params).map(transform)
            if !rows.isEmpty { detail.sections.append(DetailSection(title, columns, rows)) }
        }
        func items(_ title: String, _ table: String, _ key: String) throws {
            try section(title, ["素材", "数量"], "SELECT A.*,N.Itm_Name_\(l) AS name FROM \(table) A JOIN ID_Itm_Name N USING(Itm_ID) WHERE A.\(key)=?", [id]) { r in
                DetailRow([r.text("name"), "×\(r.int("Qty"))" + (r["Type"] == "P" ? " · 生产" : r["Type"] == "U" ? " · 强化" : "")], target: EntryRef(.items, r.int("Itm_ID")))
            }
        }
        func skills(_ table: String, _ key: String) throws {
            try section("装备技能", ["技能", "等级"], "SELECT A.*,N.SklTree_Name_\(l) AS name FROM \(table) A JOIN ID_SklTree_Name N USING(SklTree_ID) WHERE A.\(key)=?", [id]) { r in DetailRow([r.text("name"), "Lv.\(r.int("Pt"))"], target: EntryRef(.skills, r.int("SklTree_ID"))) }
        }
        func description(_ table: String, _ key: String, _ column: String) throws {
            detail.description = try database.query("SELECT \(column)_\(l) AS value FROM \(table) WHERE \(key)=?", [id]).first?.text("value") ?? ""
        }
        switch category {
        case .weapons:
            stat("攻击力", "Atk"); detail.stats.append(("会心率", "\(Int((f.double("Affinity") * 100).rounded()))%")); stat("防御加成", "Def")
            stat("稀有度", "Rare"); detail.stats.append(("普通插槽", entry.slots.isEmpty ? "—" : entry.slots.map(String.init).joined(separator: " · ")))
            stat("百龙插槽", "SlotR"); stat("生产费", "ProPx", suffix: " z"); stat("强化费", "LvUpPx", suffix: " z")
            for n in 1...2 where f.int("SpAtk\(n)_ID") > 0 {
                let type = try database.query("SELECT Wpn_SpAtk_\(l) AS name FROM ID_Wpn_SpAtk WHERE Wpn_SpAtk_ID=?", [f.text("SpAtk\(n)_ID")]).first?.text("name") ?? "属性"
                detail.stats.append((type, f.text("SpAtk\(n)_Pt")))
            }
            let special = [("GLShot_ID", "ID_Wpn_GLShot", "Wpn_GLShot", "炮击"), ("AxePhial_ID", "ID_Wpn_AxePhial", "Wpn_AxePhial", "瓶类型"), ("BGDeviation_ID", "ID_Wpn_BGDeviation", "Wpn_BGDeviation", "偏移"), ("BGReload_ID", "ID_Wpn_BGReload", "Wpn_BGReload", "装填"), ("BGRecoil_ID", "ID_Wpn_BGRecoil", "Wpn_BGRecoil", "后坐力"), ("BowArc_ID", "ID_Wpn_BowArc", "Wpn_BowArc", "曲射")]
            for (field, table, prefix, title) in special where f.int(field) > 0 {
                let value = try database.query("SELECT \(prefix)_\(l) AS name FROM \(table) WHERE \(prefix)_ID=?", [f.text(field)]).first?.text("name") ?? ""
                if !value.isEmpty { detail.stats.append((title, value)) }
            }
            if f.int("IGKinsectLv") > 0 { stat("猎虫等级", "IGKinsectLv") }
            for n in 1...4 where f.int("BowCharge\(n)_ID") > 0 {
                let value = try database.query("SELECT Wpn_BowCharge_\(l) AS name FROM ID_Wpn_BowCharge WHERE Wpn_BowCharge_ID=?", [f.text("BowCharge\(n)_ID")]).first?.text("name") ?? ""
                detail.stats.append(("蓄力 \(n)", value))
            }
            try items("生产与强化素材", "DB_ItmtoWpn", "Wpn_ID")
            try section("狩猎笛旋律", ["旋律", "效果"], "SELECT A.HHSong_ID,N.HHSong_Name_\(l) AS name,D.HHSong_Des_\(l) AS effect FROM DB_WpntoHHSong A JOIN ID_Wpn_HHSong_Name N USING(HHSong_ID) JOIN ID_Wpn_HHSong_Des D USING(HHSong_ID) WHERE Wpn_ID=?", [id]) { r in DetailRow([r.text("name"), r.text("effect")], target: EntryRef(.melodies, r.int("HHSong_ID"))) }
            try section("弩弹药", ["弹药", "装填 / 追加", "特性"], "SELECT A.*,N.Itm_Name_\(l) AS name FROM DB_Wpn_Ammo A JOIN ID_Itm_Name N USING(Itm_ID) WHERE Wpn_ID=? AND LoadQty>0", [id]) { r in
                DetailRow([r.text("name"), "\(r.int("LoadQty")) / \(r.int("LoadQtyP"))", [r.int("BGShot_1") > 0 ? "移动射击" : "", r.int("BGShot_2") > 0 ? "移动装填" : "", r.int("BGShot_3") > 0 ? "单发自动装填" : "", r.int("BGShot_4") > 0 ? "速射" : ""].filter { !$0.isEmpty }.joined(separator: " · ")], target: EntryRef(.items, r.int("Itm_ID")))
            }
            try section("可用百龙技能", ["技能"], "SELECT A.RampSkl_ID,N.RampSkl_Name_\(l) AS name FROM DB_WpntoRampSkl A JOIN ID_RampSkl_Name N USING(RampSkl_ID) WHERE Wpn_ID=?", [id]) { r in DetailRow([r.text("name")], target: EntryRef(.rampageSkills, r.int("RampSkl_ID"))) }
        case .armor, .buddyArmor:
            stat("基础防御", "Def"); stat("强化后防御", "MaxDef"); stat("稀有度", "Rare"); stat("生产费", "Price", suffix: " z")
            for (label, key) in [("火耐性", "Res_Fire"), ("水耐性", "Res_Water"), ("雷耐性", "Res_Thunder"), ("冰耐性", "Res_Ice"), ("龙耐性", "Res_Dragon")] { stat(label, key) }
            if category == .armor {
                detail.stats.append(("等级", rankNames[safe: f.int("Rank")] ?? "—")); detail.stats.append(("外观", f.int("MorF") == 1 ? "男性" : f.int("MorF") == 2 ? "女性" : "通用"))
                detail.stats.append(("插槽", entry.slots.isEmpty ? "—" : entry.slots.map(String.init).joined(separator: " · ")))
                try skills("DB_SklTreetoAmr", "Amr_ID"); try items("生产素材", "DB_ItmtoAmr", "Amr_ID")
            } else { try items("生产素材", "DB_ItmtoPaliAmr", "PaliAmr_ID") }
        case .decorations:
            detail.decorationUnlock = decorationUnlocks[entry.reference]
            stat("所需插槽", "Slot"); stat("生产费", "Price", suffix: " z")
            try skills("DB_SklTreetoDco", "Dco_ID"); try items("生产素材", "DB_ItmtoDco", "Dco_ID")
        case .skills:
            stat("最高等级", "MaxLv"); try description("ID_SklTree_Des", "SklTree_ID", "SklTree_Des")
            detail.skillEffect = SkillEffects.effect(for: entry.reference, game: game)
            if detail.skillEffect == nil {
                try section("等级效果", ["等级", "效果"], "SELECT A.Pt,N.Skl_Des_\(l) AS effect FROM DB_Skl A JOIN ID_Skl_Des N USING(Skl_ID) WHERE SklTree_ID=? AND Valid=1 ORDER BY Pt", [id]) { r in DetailRow(["Lv.\(r.int("Pt"))", r.text("effect")]) }
            }
            try section("拥有此技能的防具", ["防具", "技能等级"], "SELECT A.*,N.Amr_Name_\(l) AS name FROM DB_SklTreetoAmr A JOIN ID_Amr_Name N USING(Amr_ID) WHERE SklTree_ID=? ORDER BY Pt DESC", [id]) { r in DetailRow([r.text("name"), "Lv.\(r.int("Pt"))"], target: EntryRef(.armor, r.int("Amr_ID"))) }
            try section("对应装饰珠", ["装饰珠", "技能等级"], "SELECT A.*,N.Dco_Name_\(l) AS name FROM DB_SklTreetoDco A JOIN ID_Dco_Name N USING(Dco_ID) WHERE SklTree_ID=? ORDER BY Pt DESC", [id]) { r in DetailRow([r.text("name"), "Lv.\(r.int("Pt"))"], target: EntryRef(.decorations, r.int("Dco_ID"))) }
        case .monsters:
            appendAnomalySources(for: entry, to: &detail)
            try section("部位肉质", ["部位", "斩 / 打 / 弹", "火 / 水 / 雷 / 冰 / 龙"], "SELECT W.*,N.Mon_Part_\(l) AS name,C.Mon_PartCond_\(l) AS condition FROM DB_Mon_Weak W JOIN ID_Mon_Part N ON W.MonPart_ID=N.Mon_Part_ID JOIN ID_Mon_PartCond C ON W.MonPart_ID=C.Mon_Part_ID WHERE Mon_ID=? ORDER BY MonPart_ID", [id]) { r in DetailRow([r.text("name") + (r.text("condition").isEmpty ? "" : " · " + r.text("condition")), ["Cut", "Impact", "Shot"].map { r.text($0) }.joined(separator: " / "), ["Fir", "Wtr", "Thd", "Ice", "Drg"].map { r.text($0) }.joined(separator: " / ")]) }
            try section("掉落与获取方式", ["素材", "方式 / 等级", "数量 · 概率"], "SELECT A.*,N.Itm_Name_\(l) AS name,T.Mon_GetItmType_\(l) AS method,R.Rank_\(l) AS rank FROM DB_ItmtoMon A JOIN ID_Itm_Name N USING(Itm_ID) JOIN ID_Mon_GetItmType T USING(Mon_GetItmType_ID) JOIN ID_Rank R USING(Rank_ID) WHERE Mon_ID=? ORDER BY Rank_ID DESC,Mon_GetItmType_ID", [id]) { r in DetailRow([r.text("name"), r.text("rank") + " · " + r.text("method"), "×\(r.int("Qty")) · \(Self.percent(r.double("Pct")))"], target: EntryRef(.items, r.int("Itm_ID"))) }
        case .items:
            appendAnomalySources(for: entry, to: &detail)
            stat("稀有度", "Rare"); stat("携带上限", "Max"); stat("买价", "Buy", suffix: " z"); stat("卖价", "Sell", suffix: " z")
            try section("怪物来源", ["怪物", "方式 / 等级", "概率"], "SELECT A.*,N.Mon_Name_\(l) AS name,T.Mon_GetItmType_\(l) AS method,R.Rank_\(l) AS rank FROM DB_ItmtoMon A JOIN ID_Mon_Name N USING(Mon_ID) JOIN ID_Mon_GetItmType T USING(Mon_GetItmType_ID) JOIN ID_Rank R USING(Rank_ID) WHERE Itm_ID=? ORDER BY Rank_ID DESC", [id]) { r in DetailRow([r.text("name"), r.text("rank") + " · " + r.text("method"), Self.percent(r.double("Pct"))], target: EntryRef(.monsters, r.int("Mon_ID"))) }
            try section("采集地图", ["地图", "等级"], "SELECT A.*,N.Loc_Name_\(l) AS name,R.Rank_\(l) AS rank FROM DB_ItmtoLoc A JOIN ID_Loc_Name N USING(Loc_ID) JOIN ID_Rank R USING(Rank_ID) WHERE Itm_ID=?", [id]) { r in DetailRow([r.text("name"), r.text("rank")], target: EntryRef(.locations, r.int("Loc_ID"))) }
            try section("任务报酬", ["任务", "概率"], "SELECT A.*,N.Qst_Name_\(l) AS name FROM DB_ItmtoQst A JOIN ID_Qst_Name N USING(Qst_ID) WHERE Itm_ID=?", [id]) { r in DetailRow([r.text("name"), Self.percent(r.double("Pct"))], target: EntryRef(.quests, r.int("Qst_ID"))) }
            for (target, table) in [(Category.weapons, "DB_ItmtoWpn"), (.armor, "DB_ItmtoAmr"), (.decorations, "DB_ItmtoDco"), (.buddyWeapons, "DB_ItmtoPaliWpn"), (.buddyArmor, "DB_ItmtoPaliAmr"), (.rampageDecorations, "DB_ItmtoRampDco")] {
                let p = target.prefix
                try section("用途 · \(target.title)", [target.title, "数量"], "SELECT A.*,N.\(p)_Name_\(l) AS name FROM \(table) A JOIN ID_\(p)_Name N USING(\(p)_ID) WHERE Itm_ID=?", [id]) { r in DetailRow([r.text("name"), "×\(r.int("Qty"))"], target: EntryRef(target, r.int(p + "_ID"))) }
            }
            try section("相关调和", ["产物", "数量"], "SELECT A.*,N.Itm_Name_\(l) AS name FROM DB_ItmtoCbo A JOIN ID_Itm_Name N ON A.ItmC_ID=N.Itm_ID WHERE ItmC_ID=? OR ItmA_ID=? OR ItmB_ID=?", [id,id,id]) { r in DetailRow([r.text("name"), "×\(r.int("Qty"))"], target: EntryRef(.recipes, r.int("Cbo_ID"))) }
        case .quests:
            stat("时间", "Time", suffix: " 分钟"); stat("报酬金", "Reward", suffix: " z"); stat("HR 点数", "HRP")
            try description("ID_Qst_Goal", "Qst_ID", "Qst_Goal")
            let monsters = (1...11).map { f.int("Mon\($0)_ID") }.filter { $0 > 0 }
            if !monsters.isEmpty { detail.sections.append(DetailSection("登场怪物", ["怪物"], monsters.map { DetailRow([name(.monsters, $0)], target: EntryRef(.monsters, $0)) })) }
            detail.sections.append(DetailSection("目的地", ["地图"], [DetailRow([name(.locations, f.int("Loc_ID"))], target: EntryRef(.locations, f.int("Loc_ID")))]))
            try section("任务报酬", ["素材", "数量", "概率"], "SELECT A.*,N.Itm_Name_\(l) AS name FROM DB_ItmtoQst A JOIN ID_Itm_Name N USING(Itm_ID) WHERE Qst_ID=?", [id]) { r in DetailRow([r.text("name"), "×\(r.int("Qty"))", Self.percent(r.double("Pct"))], target: EntryRef(.items, r.int("Itm_ID"))) }
        case .locations:
            try section("可采集素材", ["素材", "等级"], "SELECT A.*,N.Itm_Name_\(l) AS name,R.Rank_\(l) AS rank FROM DB_ItmtoLoc A JOIN ID_Itm_Name N USING(Itm_ID) JOIN ID_Rank R USING(Rank_ID) WHERE Loc_ID=? ORDER BY Rank_ID DESC", [id]) { r in DetailRow([r.text("name"), r.text("rank")], target: EntryRef(.items, r.int("Itm_ID"))) }
        case .buddyWeapons:
            stat("近身攻击", "AtkD"); stat("远程攻击", "AtkI"); stat("防御加成", "Def"); stat("生产费", "Price", suffix: " z")
            detail.stats.append(("会心率", "\(Int((f.double("Affinity") * 100).rounded()))%"))
            try items("生产素材", "DB_ItmtoPaliWpn", "PaliWpn_ID")
        case .recipes:
            stat("产出数量", "Qty"); stat("成功率", "Succ")
            let refs = [f.int("ItmA_ID"), f.int("ItmB_ID")].filter { $0 > 0 }
            detail.sections.append(DetailSection("调和材料", ["素材"], refs.map { DetailRow([name(.items, $0)], target: EntryRef(.items, $0)) }))
            detail.sections.append(DetailSection("产物", ["道具"], [DetailRow([name(.items, f.int("ItmC_ID"))], target: EntryRef(.items, f.int("ItmC_ID")))]))
        case .melodies:
            stat("持续时间", "Duration", suffix: " 秒"); try description("ID_Wpn_HHSong_Des", "HHSong_ID", "HHSong_Des")
            try section("对应武器", ["狩猎笛"], "SELECT A.Wpn_ID,N.Wpn_Name_\(l) AS name FROM DB_WpntoHHSong A JOIN ID_Wpn_Name N USING(Wpn_ID) WHERE HHSong_ID=?", [id]) { r in DetailRow([r.text("name")], target: EntryRef(.weapons, r.int("Wpn_ID"))) }
        case .dango:
            try description("ID_KtchSkl_Des", "KtchSkl_ID", "KtchSkl_Des")
            detail.dangoEffect = DangoEffects.effect(for: entry.reference, game: game)
        case .awards: try description("ID_Awd_Des", "Awd_ID", "Awd_Des")
        case .rampageSkills:
            try description("ID_RampSkl_Des", "RampSkl_ID", "RampSkl_Des"); try items("所需素材", "DB_ItmtoRampSkl", "RampSkl_ID")
        case .rampageDecorations:
            detail.decorationUnlock = decorationUnlocks[entry.reference]
            stat("所需百龙插槽", "Slot"); stat("生产费", "Price", suffix: " z"); try items("生产素材", "DB_ItmtoRampDco", "RampDco_ID")
            detail.sections.append(DetailSection("百龙技能", ["技能"], [DetailRow([name(.rampageSkills, f.int("RampSkl_ID"))], target: EntryRef(.rampageSkills, f.int("RampSkl_ID")))]))
        case .expeditions:
            try section("可获取素材", ["素材", "数量", "概率"], "SELECT A.*,N.Itm_Name_\(l) AS name FROM DB_ItmtoPaliTeam A JOIN ID_Itm_Name N USING(Itm_ID) WHERE Loc_ID=? AND Rank_ID=?", [f.text("Loc_ID"),f.text("Rank_ID")]) { r in DetailRow([r.text("name"), "×\(r.int("Qty"))", Self.percent(r.double("Pct"))], target: EntryRef(.items, r.int("Itm_ID"))) }
        case .charms: break
        }
        return detail
    }

    public func anomalyOverview(_ filter: AnomalyOverviewState) -> [AnomalyOverviewMaterial] {
        let words = filter.query.split(whereSeparator: \.isWhitespace).map(String.init)
        let matches = anomalyMaterials.filter { drop in
            guard filter.includes(drop), let item = entry(EntryRef(.items, drop.itemID)),
                  let monster = entry(EntryRef(.monsters, drop.monsterID)) else { return false }
            let text = "\(item.name) \(item.english) #\(item.id) \(monster.name) \(monster.english) #\(monster.id)"
            return words.allSatisfy { text.localizedCaseInsensitiveContains($0) }
        }
        return Dictionary(grouping: matches, by: \.itemID).keys.sorted().compactMap { itemID in
            guard let item = entry(EntryRef(.items, itemID)) else { return nil }
            let groups = Dictionary(grouping: matches.filter { $0.itemID == itemID }, by: \.monsterID)
            let monsters = groups.keys.sorted().compactMap { monsterID -> AnomalyOverviewMonster? in
                guard let monster = entry(EntryRef(.monsters, monsterID)) else { return nil }
                return AnomalyOverviewMonster(monster: monster, drops: groups[monsterID] ?? [])
            }
            return AnomalyOverviewMaterial(item: item, monsters: monsters)
        }
    }

    private func appendAnomalySources(for entry: Entry, to detail: inout EntryDetail) {
        let isItem = entry.reference.category == .items
        let drops = anomalyMaterials.filter { isItem ? $0.itemID == entry.id : $0.monsterID == entry.id }
        guard !drops.isEmpty else { return }
        let targetCategory: Category = isItem ? .monsters : .items
        let rows = drops.map { drop in
            let id = isItem ? drop.monsterID : drop.itemID
            return DetailRow([name(targetCategory, id), drop.levelText, drop.methodText], target: EntryRef(targetCategory, id))
        }
        let source = isItem ? "https://mhrise.mhrice.info/item/normal_\(entry.id).html" : drops[0].source
        detail.sections.append(DetailSection(isItem ? "怪异化素材来源" : "怪异化素材", [isItem ? "目标怪物" : "素材", "讨究等级／任务", "获取方式"], rows,
            note: "等级指怪异讨究任务等级。高等级任务仍可能在追加报酬中给出低阶素材；剥取／部位破坏按各自等级范围。怪异任务与特别探究单独列出。",
            sourceURL: URL(string: source)))
    }

    public static func percent(_ value: Double) -> String { String(format: "%.0f%%", value * 100) }

    public var availableCategories: [Category] { Category.allCases.filter { !all($0).isEmpty } }
    public var sourceLabel: String { game == .sunbreak ? "Ping’s MHRS Dex · 16.0.1" : (game == .iceborne ? "Gathering Hall Studios" : "MHDB 解包数据") + " · 离线快照" }

    private func loadExternal() throws {
        let decoder = JSONDecoder()
        metadata = Dictionary(uniqueKeysWithValues: try database.query("SELECT * FROM metadata").map { ($0.text("key"), $0.text("value")) })
        for row in try database.query("SELECT category,id,fields FROM entries ORDER BY id") {
            guard let category = Category(rawValue: row.text("category")) else { continue }
            var fields = try decoder.decode(Row.self, from: Data(row.text("fields").utf8))
            fields["name"] = fields["name_\(language)"] ?? fields["english"]
            let entry = Entry(reference: EntryRef(category, row.int("id")), fields: fields)
            entries[category, default: []].append(entry); lookup[entry.reference] = entry
        }
        func points(_ e: Entry) -> [Int: Int] { (try? decoder.decode([Int: Int].self, from: Data(e.fields.text("Skills").utf8))) ?? [:] }
        let armor = all(.armor).map { e in ArmorPiece(id: e.id, part: e.fields.int("Part"), gender: e.fields.int("MorF"), rank: e.fields.int("Rank"), defense: e.fields.int("MaxDef"), slots: e.slots, skills: points(e)) }
        let jewels = all(.decorations).map { e in Decoration(id: e.id, slot: e.fields.int("Slot"), skills: points(e), allowedOn: e.fields.text("AllowedOn").isEmpty ? "any" : e.fields.text("AllowedOn")) }
        equipment = EquipmentSnapshot(armor: armor, decorations: jewels, skills: all(.skills).map { Skill(id: $0.id, name: $0.name, maxLevel: $0.fields.int("MaxLv")) }, weaponSlots: Dictionary(uniqueKeysWithValues: all(.weapons).map { ($0.id, $0.slots) }))
        equipment.weaponSkills = Dictionary(uniqueKeysWithValues: all(.weapons).map { ($0.id, points($0)) })
        equipment.armorBonuses = try Dictionary(uniqueKeysWithValues: all(.armor).map { ($0.id, try decoder.decode([EquipmentBonus].self, from: Data(($0.fields["Bonuses"] ?? "[]").utf8))) })
        equipment.separateDecorationKinds = game == .wilds
    }

    private struct StoredDetail: Decodable {
        var stats: [[String]]
        var sections: [Section]
        struct Section: Decodable { var title: String; var columns: [String]; var rows: [Item] }
        struct Item: Decodable { var cells: [String]; var target: EntryRef? }
    }
    private func externalDetail(_ entry: Entry) throws -> EntryDetail {
        var result = EntryDetail(); let f = entry.fields
        if entry.rarity > 0 { result.stats.append(("稀有度", "R\(entry.rarity)")) }
        if entry.reference.category == .weapons {
            result.stats += [("攻击", f.text("Atk")), ("会心率", Self.percent(f.double("Affinity"))), ("防御加成", f.text("Def"))]
        }
        if entry.reference.category == .armor {
            result.stats += [("基础防御", f.text("Def")), ("强化后防御", f.text("MaxDef")), ("火／水／雷／冰／龙", ["Fire","Water","Thunder","Ice","Dragon"].map { f.text("Res_" + $0) }.joined(separator: " / "))]
        }
        if [.weapons,.armor].contains(entry.reference.category) { result.stats.append(("插槽", entry.slots.isEmpty ? "—" : entry.slots.map(String.init).joined(separator: " · "))) }
        result.description = f.text("description_\(language)")
        if let row = try database.query("SELECT detail FROM entries WHERE category=? AND id=?", [entry.reference.category.rawValue, String(entry.id)]).first {
            let stored = try JSONDecoder().decode(StoredDetail.self, from: Data(row.text("detail").utf8))
            result.stats += stored.stats.compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil }
            result.sections = stored.sections.map { section in
                DetailSection(section.title, section.columns, section.rows.map { row in
                    var cells = row.cells
                    if let target = row.target, cells.first == "@name" { cells[0] = name(target.category, target.id) }
                    return DetailRow(cells, target: row.target)
                })
            }
        }
        if entry.reference.category == .monsters {
            let zones = try hitzones(entry.id)
            if !zones.isEmpty { result.sections.insert(DetailSection("部位肉质", ["部位／状态", "斩 / 打 / 弹", "火 / 水 / 雷 / 冰 / 龙"], zones.map { z in DetailRow([z.name, [z.cut,z.impact,z.shot].map { String(format: "%g", $0) }.joined(separator: " / "), [z.fire,z.water,z.thunder,z.ice,z.dragon].map { String(format: "%g",$0) }.joined(separator: " / ")]) }), at: 0) }
        }
        return result
    }

    public func hitzones(_ monsterID: Int) throws -> [Hitzone] {
        if game != .sunbreak {
            let data = try database.query("SELECT hitzones FROM entries WHERE category='monsters' AND id=?", [String(monsterID)]).first?.text("hitzones") ?? "[]"
            return try JSONDecoder().decode([Hitzone].self, from: Data(data.utf8))
        }
        return try database.query("SELECT W.*,N.Mon_Part_\(language) AS name,C.Mon_PartCond_\(language) AS condition FROM DB_Mon_Weak W JOIN ID_Mon_Part N ON W.MonPart_ID=N.Mon_Part_ID JOIN ID_Mon_PartCond C ON W.MonPart_ID=C.Mon_Part_ID WHERE Mon_ID=? ORDER BY MonPart_ID", [String(monsterID)]).map { r in
            Hitzone(name: r.text("name") + (r.text("condition").isEmpty ? "" : " · " + r.text("condition")) + " #\(r.int("MonPart_ID"))", cut: r.double("Cut"), impact: r.double("Impact"), shot: r.double("Shot"), fire: r.double("Fir"), water: r.double("Wtr"), thunder: r.double("Thd"), ice: r.double("Ice"), dragon: r.double("Drg"))
        }
    }
}
