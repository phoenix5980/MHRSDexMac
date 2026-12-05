import Foundation

public struct SkillEffect: Identifiable, Sendable {
    public let id: Int
    public let english: String
    public let name: String
    public let levels: [String]
    public let notes: [String]
    public let caveats: [String]
    init(_ id: Int, _ english: String, _ name: String, _ levels: [String], notes: [String] = [], caveats: [String] = []) {
        self.id = id; self.english = english; self.name = name; self.levels = levels
        self.notes = notes; self.caveats = caveats
    }
    public var referenceTitle: String { id <= 111 ? "解包参考表 · 本体技能" : "解包参考表 · sb技能" }
    public var referenceURL: URL {
        URL(string: "https://docs.qq.com/sheet/DRnVXcXREV2hXRmZx?tab=" + (id <= 111 ? "ewogfu" : "BB08J2"))!
    }
    public static let supplementalURL = URL(string: "https://kuroyonhon.com/mhrisesb/program/skill.php")!
    public func level(_ level: Int) -> String? { levels[safe: level - 1] }
}

public enum SkillEffects {
    public static var all: [SkillEffect] { entries }
    private static let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
    private static let byEnglish = Dictionary(uniqueKeysWithValues: entries.map { ($0.english, $0) })
    public static func effect(for reference: EntryRef, game: Game) -> SkillEffect? {
        guard game == .sunbreak, reference.category == .skills else { return nil }
        return byID[reference.id]
    }
    public static func effect(english: String, game: Game) -> SkillEffect? {
        game == .sunbreak ? byEnglish[english] : nil
    }
}
