import Foundation

public enum Game: String, CaseIterable, Codable, Identifiable, Sendable {
    case sunbreak, iceborne, wilds
    public var id: String { rawValue }
    public var title: String {
        switch self { case .sunbreak: return "崛起／曙光"; case .iceborne: return "世界／冰原"; case .wilds: return "荒野" }
    }
    public var logo: String { switch self { case .sunbreak: return "MHRS DEX"; case .iceborne: return "MHWI DEX"; case .wilds: return "MH WILDS" } }
    public var subtitle: String { switch self { case .sunbreak: return "SUNBREAK · 曙光"; case .iceborne: return "ICEBORNE · 冰原"; case .wilds: return "WILDS · 荒野" } }
    public var symbol: String { switch self { case .sunbreak: return "leaf.fill"; case .iceborne: return "snowflake"; case .wilds: return "sun.haze.fill" } }
    // Preserve the original Rise profile byte-for-byte until the user actually saves it.
    public var profileName: String { self == .sunbreak ? "user.json" : "user-\(rawValue).json" }
    public var calculatorURL: URL { URL(string: "https://kuroyonhon.com/\(self == .sunbreak ? "mhrisesb" : self == .iceborne ? "mhwib" : "mhwilds")/d/dame.php")! }
    public var dataURL: URL {
        URL(string: self == .sunbreak ? "https://mhrise.kiranico.com/" : self == .iceborne ? "https://github.com/gatheringhallstudios/MHWorldData" : "https://github.com/LartTyler/mhdb-wilds-data")!
    }
}

public struct Hitzone: Codable, Identifiable, Sendable {
    public var key: String?
    public var id: String { key ?? name }
    public var name: String
    public var cut: Double, impact: Double, shot: Double
    public var fire: Double, water: Double, thunder: Double, ice: Double, dragon: Double
    public init(name: String, cut: Double, impact: Double, shot: Double, fire: Double, water: Double, thunder: Double, ice: Double, dragon: Double) {
        self.name = name; self.cut = cut; self.impact = impact; self.shot = shot
        self.fire = fire; self.water = water; self.thunder = thunder; self.ice = ice; self.dragon = dragon
    }
    public func element(_ index: Int) -> Double { [0, fire, water, thunder, ice, dragon][safe: index] ?? 0 }
}

public struct EquipmentBonus: Codable, Sendable {
    public var key: String
    public var pieces: Int
    public var skill: Int
    public var level: Int
}
