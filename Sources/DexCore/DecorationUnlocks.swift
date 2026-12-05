import Foundation

public struct DecorationUnlock: Decodable, Equatable, Sendable {
    public struct Requirement: Decodable, Equatable, Sendable {
        public enum Kind: String, Decodable, Sendable {
            case progression, monster, material, research
            public var title: String {
                switch self {
                case .progression: return "任务进度"
                case .monster: return "目标怪物"
                case .material: return "关键素材"
                case .research: return "研究等级"
                }
            }
        }
        public let kind: Kind
        public let text: String
        public let target: EntryRef?
        public let note: String?
    }

    public struct Source: Decodable, Equatable, Sendable {
        public let title: String
        public let url: URL
    }

    public let entry: EntryRef
    public let requirements: [Requirement]
    public let notes: [String]
    public let sources: [Source]

    public static func load(resourceURL: URL) throws -> [EntryRef: Self] {
        struct Payload: Decodable { let schemaVersion: Int; let entries: [DecorationUnlock] }
        let data = try Data(contentsOf: resourceURL.appendingPathComponent("sunbreak-decoration-unlocks.json"))
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard payload.schemaVersion == 1 else { throw DexError("装饰珠解锁资料版本不兼容") }
        var result: [EntryRef: Self] = [:]
        for record in payload.entries {
            guard [.decorations, .rampageDecorations].contains(record.entry.category), record.entry.id > 0,
                  result[record.entry] == nil, !record.requirements.isEmpty, !record.sources.isEmpty else {
                throw DexError("装饰珠解锁资料缺失、重复或类别错误")
            }
            for requirement in record.requirements {
                guard !requirement.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw DexError("装饰珠解锁条件为空")
                }
                if let target = requirement.target {
                    let expected: Category
                    switch requirement.kind {
                    case .progression: expected = .quests
                    case .monster: expected = .monsters
                    case .material: expected = .items
                    case .research: throw DexError("研究等级条件不应链接图鉴条目")
                    }
                    guard target.id > 0, target.category == expected else { throw DexError("装饰珠解锁条件链接无效") }
                } else if [.monster, .material].contains(requirement.kind) {
                    throw DexError("装饰珠关键怪物或素材链接缺失")
                }
            }
            for source in record.sources {
                guard source.url.scheme == "https", !source.title.isEmpty,
                      ["mhrise.mhrice.info", "forum.gamer.com.tw", "gamewith.jp"].contains(source.url.host ?? "") else {
                    throw DexError("装饰珠解锁资料来源无效")
                }
            }
            result[record.entry] = record
        }
        return result
    }
}
