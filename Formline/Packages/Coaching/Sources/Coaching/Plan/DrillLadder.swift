import Core

/// Chooses the drills of a plan and how they progress. Pure; no dates, no copy.
struct DrillLadder: Sendable {
    /// A plan works through at most this many drills.
    static let length = 4

    let library: DrillLibrary
    let flags: FeatureFlags
    let level: DrillLevel
    /// Longest a session may be; drills longer than this are never offered.
    let sessionMinuteCap: Int

    /// Up to `count` drills for one target, easiest first.
    ///
    /// Drills at the runner's own level are preferred (file order), then easier levels, nearest first.
    /// Harder drills are used only when nothing at or below the runner's level targets the pair. Drills in
    /// `excluding` (already in the plan for the other Focus) still count as targeting the pair: when they are
    /// the only suitable ones, the result is empty rather than a drill that is too hard.
    func picks(for target: FocusTarget, count: Int, excluding: Set<String> = []) -> [Drill] {
        let suitable = library.drills(for: target, flags: flags).enumerated().filter { $0.element.minutes <= sessionMinuteCap }
        let pool = suitable.filter { !excluding.contains($0.element.id) }
        let atOrBelow = DrillLevel.allCases.filter { $0 <= level }.sorted(by: >)
        let above = DrillLevel.allCases.filter { $0 > level }.sorted()
        var chosen = take(count, from: pool, levels: atOrBelow)
        if chosen.isEmpty, !suitable.contains(where: { $0.element.level <= level }) {
            chosen = take(count, from: pool, levels: above)
        }
        return chosen.sorted { ($0.element.level, $0.offset) < ($1.element.level, $1.offset) }.map(\.element)
    }

    private func take(_ count: Int, from pool: [EnumeratedSequence<[Drill]>.Element], levels: [DrillLevel]) -> [EnumeratedSequence<[Drill]>.Element] {
        var chosen: [EnumeratedSequence<[Drill]>.Element] = []
        for level in levels {
            for entry in pool where entry.element.level == level && chosen.count < count {
                chosen.append(entry)
            }
        }
        return chosen
    }

    /// The ordered drills a plan works through. One target: its four picks, easiest first. Two targets: two
    /// picks each, taken in rounds (each target's easier pick, then each target's harder pick) so the first
    /// week touches both; within a round the easier drill comes first. Topped up from either target when one
    /// runs short.
    func ladder(for targets: [FocusTarget]) -> [Drill] {
        guard let first = targets.first else { return [] }
        guard targets.count > 1 else { return picks(for: first, count: Self.length) }

        var used = Set<String>()
        var perTarget: [[Drill]] = []
        for target in targets {
            let chosen = picks(for: target, count: Self.length / targets.count, excluding: used)
            used.formUnion(chosen.map(\.id))
            perTarget.append(chosen)
        }
        var ladder: [Drill] = []
        for rank in 0..<Self.length {
            let round = perTarget.compactMap { rank < $0.count ? $0[rank] : nil }
            ladder += round.enumerated().sorted { ($0.element.level, $0.offset) < ($1.element.level, $1.offset) }.map(\.element)
        }
        for target in targets where ladder.count < Self.length {
            for drill in picks(for: target, count: Self.length, excluding: used) where ladder.count < Self.length {
                ladder.append(drill)
                used.insert(drill.id)
            }
        }
        return Array(ladder.prefix(Self.length))
    }

    /// The drills of one session in `week` (1…3):
    /// week 1 = the first two drills, week 2 = those plus the third, week 3 = drops the first and adds the fourth.
    /// Trailing drills are dropped until the session fits the minute cap.
    func drills(inWeek week: Int, ladder: [Drill]) -> [Drill] {
        let range: Range<Int>
        switch week {
        case ...1: range = 0..<min(2, ladder.count)
        case 2: range = 0..<min(3, ladder.count)
        default: range = ladder.count >= Self.length ? 1..<Self.length : 0..<min(3, ladder.count)
        }
        return fitted(Array(ladder[range]))
    }

    /// Drops drills from the end until the total is within the cap.
    func fitted(_ drills: [Drill]) -> [Drill] {
        var kept = drills
        while kept.count > 1, kept.reduce(0, { $0 + $1.minutes }) > sessionMinuteCap { kept.removeLast() }
        return kept.filter { $0.minutes <= sessionMinuteCap }
    }

    /// Light, general drills for a maintenance plan: one per category group, rotating week to week.
    /// Running-with-a-cue drills are left out because nothing needs changing.
    func maintenanceDrill(categories: [DrillCategory], rotation: Int) -> Drill? {
        let available = library.drills(flags: flags).filter { $0.minutes <= sessionMinuteCap && categories.contains($0.category) }
        let atLevel = available.filter { $0.level <= level }
        let pool = atLevel.isEmpty ? available : atLevel
        guard !pool.isEmpty else { return nil }
        return pool[rotation % pool.count]
    }
}
