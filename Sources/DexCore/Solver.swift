import Foundation

public final class SearchCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    public init() {}
    public func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    public var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
}

public struct SearchOptions: Sendable {
    public var requirements: [Int: Int]
    public var gender: Int = 1
    public var masterRankOnly = true
    public var weaponID = 0
    public var talisman: Talisman?
    public var maxResults = 20
    public var timeLimit: Double = 12
    public var nodeLimit = 2_000_000
    public init(requirements: [Int: Int]) { self.requirements = requirements }
}
public enum SearchFinish: String, Codable, Sendable { case exhausted, limit, timeLimit, cancelled }
public struct SearchReport: Codable, Sendable {
    public var builds: [Loadout]
    public var finish: SearchFinish
    public var nodes: Int
    public var elapsed: Double
    public var candidateCounts: [Int]
}

/// Searches base armor/decoration skill points. Conditional effects and augmentation
/// are deliberately excluded from this model; the UI states that scope.
public final class ArmorSolver {
    private let equipment: EquipmentSnapshot
    private let options: SearchOptions
    private let cancellation: SearchCancellation
    private let skillIDs: [Int]
    private let target: [Int]
    private var nodes = 0
    private var start = Date()
    private var builds: [Loadout] = []
    private var stop: SearchFinish?
    private var groups: [[Candidate]] = []
    private var suffixSkills: [[Int]] = []
    private var suffixSlots: [[Int]] = []
    private var jewels: [Jewel] = []
    private var failMemo: Set<[Int]> = []
    private struct Candidate { var piece: ArmorPiece; var points: [Int]; var cumulative: [Int] }
    private struct Jewel { var id: Int; var slot: Int; var points: [Int]; var kind: String }
    private var slotCount: Int { equipment.separateDecorationKinds ? 8 : 4 }
    private func accepts(_ jewel: Jewel, tier: Int) -> Bool {
        jewel.slot <= tier % 4 + 1 && (!equipment.separateDecorationKinds || jewel.kind == "any" || jewel.kind == (tier >= 4 ? "weapon" : "armor"))
    }

    public init(equipment: EquipmentSnapshot, options: SearchOptions, cancellation: SearchCancellation = SearchCancellation()) {
        self.equipment = equipment; self.options = options; self.cancellation = cancellation
        skillIDs = options.requirements.keys.filter { (options.requirements[$0] ?? 0) > 0 }.sorted()
        target = skillIDs.map { options.requirements[$0]! }
    }

    public func search() -> SearchReport {
        start = Date()
        guard !skillIDs.isEmpty else { return report([]) }
        jewels = equipment.decorations.compactMap { d in
            let points = skillIDs.map { d.skills[$0] ?? 0 }
            return points.contains(where: { $0 > 0 }) && (1...4).contains(d.slot) ? Jewel(id: d.id, slot: d.slot, points: points, kind: d.allowedOn) : nil
        }
        for part in 1...5 {
            var all: [Candidate] = []
            for piece in equipment.armor {
                guard piece.part == part, piece.gender == 3 || piece.gender == options.gender, !options.masterRankOnly || piece.rank == 3 else { continue }
                let points: [Int] = skillIDs.indices.map { i in min(piece.skills[skillIDs[i]] ?? 0, target[i]) }
                let cumulative: [Int] = (1...4).map { tier in piece.slots.filter { $0 >= tier }.count }
                all.append(Candidate(piece: piece, points: points, cumulative: cumulative))
            }
            all.sort { $0.piece.defense == $1.piece.defense ? $0.piece.id < $1.piece.id : $0.piece.defense > $1.piece.defense }
            var frontier: [Candidate] = []
            for candidate in all {
                if frontier.contains(where: { dominates($0, candidate) }) { continue }
                frontier.removeAll { dominates(candidate, $0) }
                frontier.append(candidate)
            }
            frontier.sort { score($0) > score($1) }
            groups.append(frontier)
        }
        let counts = groups.map(\.count)
        guard !groups.contains(where: \.isEmpty) else { return report(counts) }
        groups.sort { $0.count < $1.count }
        suffixSkills = Array(repeating: Array(repeating: 0, count: skillIDs.count), count: 6)
        suffixSlots = Array(repeating: Array(repeating: 0, count: slotCount), count: 6)
        for depth in stride(from: 4, through: 0, by: -1) {
            for skill in skillIDs.indices { suffixSkills[depth][skill] = suffixSkills[depth + 1][skill] + (groups[depth].map { $0.points[skill] }.max() ?? 0) }
            // Independent maxima are an overestimate, preserving the pruning bound.
            for tier in 0..<4 { suffixSlots[depth][tier] = suffixSlots[depth + 1][tier] + (groups[depth].map { c in c.piece.slots.filter { $0 == tier + 1 }.count }.max() ?? 0) }
        }
        let initialPoints = skillIDs.map { (options.talisman?.skills[$0] ?? 0) + (equipment.weaponSkills[options.weaponID]?[$0] ?? 0) }
        var initialSlots = Array(repeating: 0, count: slotCount)
        for slot in equipment.weaponSlots[options.weaponID] ?? [] where (1...4).contains(slot) { initialSlots[slot - 1 + (equipment.separateDecorationKinds ? 4 : 0)] += 1 }
        for slot in options.talisman?.slots ?? [] where (1...4).contains(slot) { initialSlots[slot - 1] += 1 }
        visit(0, points: initialPoints, slots: initialSlots, selected: [])
        return report(counts)
    }
    private func report(_ counts: [Int]) -> SearchReport { SearchReport(builds: builds, finish: stop ?? .exhausted, nodes: nodes, elapsed: Date().timeIntervalSince(start), candidateCounts: counts) }
    private func dominates(_ a: Candidate, _ b: Candidate) -> Bool {
        a.piece.defense >= b.piece.defense && zip(a.points, b.points).allSatisfy { $0 >= $1 } && zip(a.cumulative, b.cumulative).allSatisfy { $0 >= $1 }
    }
    private func score(_ c: Candidate) -> Int { c.points.reduce(0,+) * 20 + c.cumulative.reduce(0,+) * 3 + c.piece.defense / 20 }
    private func interrupted() -> Bool {
        nodes += 1
        if stop != nil { return true }
        if nodes == 1 || nodes % 128 == 0 {
            if cancellation.isCancelled { stop = .cancelled }
            else if nodes >= options.nodeLimit || Date().timeIntervalSince(start) >= options.timeLimit { stop = .timeLimit }
        }
        return stop != nil
    }
    private func optimistic(_ deficit: [Int], slots: [Int]) -> Bool {
        for skill in skillIDs.indices where deficit[skill] > 0 {
            var possible = 0
            for tier in 0..<slotCount where slots[tier] > 0 {
                let gain = jewels.filter { accepts($0, tier: tier) }.map { $0.points[skill] }.max() ?? 0
                possible += slots[tier] * gain
            }
            if possible < deficit[skill] { return false }
        }
        return true
    }
    private func visit(_ depth: Int, points: [Int], slots: [Int], selected: [ArmorPiece]) {
        guard !interrupted() else { return }
        let lowerDeficit = skillIDs.indices.map { max(0, target[$0] - points[$0] - suffixSkills[depth][$0]) }
        let upperSlots = (0..<slotCount).map { slots[$0] + suffixSlots[depth][$0] }
        guard optimistic(lowerDeficit, slots: upperSlots) else { return }
        if depth == 5 {
            let deficit = skillIDs.indices.map { max(0, target[$0] - points[$0]) }
            failMemo.removeAll(keepingCapacity: true)
            if let chosen = fill(deficit, slots: slots) {
                var build = Loadout(); build.name = "方案 \(builds.count + 1)"; build.weaponID = options.weaponID; build.talismanID = options.talisman?.id
                for piece in selected { build.armorIDs[piece.part - 1] = piece.id }
                let talismans = options.talisman.map { [$0] } ?? []
                guard BuildEngine.assign(chosen, to: &build, equipment: equipment, talismans: talismans) else { return }
                let totals = BuildEngine.skills(build, equipment: equipment, talismans: talismans)
                guard options.requirements.allSatisfy({ (totals[$0.key] ?? 0) >= $0.value }) else { return }
                builds.append(build)
                if builds.count >= options.maxResults { stop = .limit }
            }
            return
        }
        for candidate in groups[depth] {
            var nextSlots = slots
            for size in candidate.piece.slots where (1...4).contains(size) { nextSlots[size - 1] += 1 }
            visit(depth + 1, points: zip(points, candidate.points).map(+), slots: nextSlots, selected: selected + [candidate.piece])
            if stop != nil { return }
        }
    }
    private func fill(_ deficits: [Int], slots: [Int]) -> [Int]? {
        guard !interrupted() else { return nil }
        if deficits.allSatisfy({ $0 <= 0 }) { return [] }
        let key = deficits + slots
        if failMemo.contains(key) { return nil }
        guard optimistic(deficits, slots: slots) else { failMemo.insert(key); return nil }
        let unmet = skillIDs.indices.filter { deficits[$0] > 0 }
        let skill = unmet.min { a, b in jewels.filter { $0.points[a] > 0 }.count < jewels.filter { $0.points[b] > 0 }.count }!
        let choices = jewels.filter { $0.points[skill] > 0 }.sorted {
            let a = zip($0.points, deficits).map { min($0,$1) }.reduce(0,+)
            let b = zip($1.points, deficits).map { min($0,$1) }.reduce(0,+)
            return a == b ? $0.slot < $1.slot : a > b
        }
        for jewel in choices {
            guard let index = (0..<slotCount).first(where: { slots[$0] > 0 && accepts(jewel, tier: $0) }) else { continue }
            var remainingSlots = slots; remainingSlots[index] -= 1
            let remaining = zip(deficits, jewel.points).map { max(0, $0 - $1) }
            if let rest = fill(remaining, slots: remainingSlots) { return [jewel.id] + rest }
            if stop != nil { return nil }
        }
        failMemo.insert(key)
        return nil
    }
}
