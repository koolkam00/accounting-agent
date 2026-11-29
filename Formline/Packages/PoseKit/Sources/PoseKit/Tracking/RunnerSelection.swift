import Core
import Foundation

/// The whole-clip rule: given everyone who was followed through a clip, which of them is the runner.
/// See `RunnerTracker` for the rule in words.
enum RunnerSelection {
    /// Ids of the tracklets that make up the runner's passes. Empty only when nobody was followed.
    static func runnerTrackletIDs(among tracklets: [Tracklet], configuration: RunnerTracker.Configuration) -> Set<Int> {
        var pool = tracklets
        if configuration.prefersMovingPerson {
            let movers = tracklets.filter { $0.lifetimeMovement(configuration) == .moving }
            if !movers.isEmpty { pool = movers }
        }
        let ranked = pool.sorted(by: outranks)
        guard let longest = ranked.first else { return [] }
        var chosen = passes(of: longest, among: ranked, configuration: configuration)

        // "Prefer the largest person": time in view only decides between people of similar size. Someone in the
        // background who is in the picture for the whole clip must not outrank a runner who crosses it in three
        // seconds, so a clearly larger person takes precedence — unless they were there too briefly to be the
        // subject of the clip (a passer-by close to the camera, a detector ghost).
        let share = min(1, max(0, configuration.minimumLargerPersonTimeShare))
        let needed = share * timeInView(chosen)
        for candidate in ranked.dropFirst() where isClearlySmaller(longest, than: candidate, configuration: configuration) {
            let candidatePasses = passes(of: candidate, among: ranked, configuration: configuration)
            guard timeInView(candidatePasses) >= needed else { continue }
            chosen = candidatePasses
            break
        }
        return Set(chosen.map(\.id))
    }

    /// `main` plus every other stretch that could be a further pass of the same person: long enough, of similar
    /// height, and not overlapping a stretch already kept. `ranked` is in `outranks` order.
    static func passes(of main: Tracklet, among ranked: [Tracklet], configuration: RunnerTracker.Configuration) -> [Tracklet] {
        var kept = [main]
        let ratio = min(1, max(0, configuration.minimumPassHeightRatio))
        for tracklet in ranked where tracklet.id != main.id {
            guard tracklet.duration >= configuration.minimumAdditionalPassSeconds else { continue }
            let similarity = min(tracklet.meanHeight, main.meanHeight) / max(tracklet.meanHeight, main.meanHeight)
            guard similarity >= ratio else { continue }
            guard !kept.contains(where: { $0.overlaps(tracklet) }) else { continue }
            kept.append(tracklet)
        }
        return kept
    }

    /// Seconds in view, summed over passes.
    static func timeInView(_ passes: [Tracklet]) -> TimeInterval {
        passes.reduce(0) { $0 + $1.duration }
    }

    /// `true` when `a` is under `minimumPassHeightRatio` of `b`'s height — the same "clearly smaller" as the live rule.
    static func isClearlySmaller(_ a: Tracklet, than b: Tracklet, configuration: RunnerTracker.Configuration) -> Bool {
        a.meanHeight < min(1, max(0, configuration.minimumPassHeightRatio)) * b.meanHeight
    }

    /// "Largest for longest" first: body height × time in view. Ties go to the taller person, then to whoever
    /// appeared first, then to the lower id — so the order never depends on how detections were listed.
    static func outranks(_ a: Tracklet, _ b: Tracklet) -> Bool {
        let scoreA = a.meanHeight * a.duration
        let scoreB = b.meanHeight * b.duration
        if scoreA != scoreB { return scoreA > scoreB }
        if a.meanHeight != b.meanHeight { return a.meanHeight > b.meanHeight }
        if a.firstTimestamp != b.firstTimestamp { return a.firstTimestamp < b.firstTimestamp }
        return a.id < b.id
    }
}
