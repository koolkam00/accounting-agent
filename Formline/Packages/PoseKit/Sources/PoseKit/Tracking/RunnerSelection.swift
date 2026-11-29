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
        guard let main = ranked.first else { return [] }

        var kept = [main]
        let ratio = min(1, max(0, configuration.minimumPassHeightRatio))
        for tracklet in ranked.dropFirst() {
            guard tracklet.duration >= configuration.minimumAdditionalPassSeconds else { continue }
            let similarity = min(tracklet.meanHeight, main.meanHeight) / max(tracklet.meanHeight, main.meanHeight)
            guard similarity >= ratio else { continue }
            guard !kept.contains(where: { $0.overlaps(tracklet) }) else { continue }
            kept.append(tracklet)
        }
        return Set(kept.map(\.id))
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
