import Core
import Foundation

/// Decides, frame by frame, which detection continues which person ("keep following the same person by
/// proximity and continuity"). It knows nothing about who the runner is.
///
/// Per frame: (1) people unseen for longer than `maximumGapSeconds` are retired; (2) every remaining person
/// predicts where they should be now; (3) detections within the match radius and of a compatible height are
/// paired with people nearest-first, each person and each detection used once; (4) unpaired detections start
/// new people.
struct TrackletAssociator: Sendable {
    struct Assignment: Sendable {
        let trackletID: Int
        let measurement: PersonMeasurement
    }

    let configuration: RunnerTracker.Configuration
    /// Keep retired people (whole-clip resolution) or forget them (live tracking, bounded memory).
    let retainsRetired: Bool
    /// People currently followed, ascending by id.
    private(set) var active: [Tracklet] = []
    private(set) var retired: [Tracklet] = []
    private var nextID = 0
    private var lastTimestamp: TimeInterval?

    init(configuration: RunnerTracker.Configuration, retainsRetired: Bool) {
        self.configuration = configuration
        self.retainsRetired = retainsRetired
    }

    /// Everyone ever followed (retired first), for whole-clip resolution.
    var allTracklets: [Tracklet] { retired + active }

    /// Feeds one frame's detections. Returns which person each usable detection belongs to, or `nil` when the
    /// frame is ignored because its timestamp is not finite or not later than the previous frame's.
    mutating func ingest(_ people: [PoseFrame], at timestamp: TimeInterval) -> [Assignment]? {
        guard timestamp.isFinite else { return nil }
        if let last = lastTimestamp, timestamp <= last { return nil }
        lastTimestamp = timestamp
        retire(before: timestamp)

        let measurements = people.compactMap { PersonMeasurement($0, configuration: configuration) }
            .sorted(by: PersonMeasurement.canonicalOrder)
        var trackletOfMeasurement = [Int?](repeating: nil, count: measurements.count)
        var isTrackletTaken = [Bool](repeating: false, count: active.count)
        for pair in candidatePairs(measurements, at: timestamp) where !isTrackletTaken[pair.tracklet] && trackletOfMeasurement[pair.measurement] == nil {
            isTrackletTaken[pair.tracklet] = true
            trackletOfMeasurement[pair.measurement] = pair.tracklet
        }

        var assignments: [Assignment] = []
        assignments.reserveCapacity(measurements.count)
        for (index, measurement) in measurements.enumerated() {
            if let position = trackletOfMeasurement[index] {
                active[position].append(measurement, timestamp: timestamp, configuration: configuration)
                assignments.append(Assignment(trackletID: active[position].id, measurement: measurement))
            } else {
                let tracklet = Tracklet(id: nextID, measurement: measurement, timestamp: timestamp, configuration: configuration)
                nextID += 1
                active.append(tracklet)
                assignments.append(Assignment(trackletID: tracklet.id, measurement: measurement))
            }
        }
        return assignments
    }

    private mutating func retire(before timestamp: TimeInterval) {
        var kept: [Tracklet] = []
        kept.reserveCapacity(active.count)
        for tracklet in active {
            if timestamp - tracklet.lastTimestamp > configuration.maximumGapSeconds {
                if retainsRetired { retired.append(tracklet) }
            } else {
                kept.append(tracklet)
            }
        }
        active = kept
    }

    private struct Pair {
        let tracklet: Int
        let measurement: Int
        /// Distance from the predicted position, in the person's body heights.
        let distance: Double
    }

    /// Every (person, detection) pair that passes the distance and height gates, nearest first.
    private func candidatePairs(_ measurements: [PersonMeasurement], at timestamp: TimeInterval) -> [Pair] {
        var pairs: [Pair] = []
        let heightRatio = min(1, max(0, configuration.minimumHeightRatio))
        for (trackletIndex, tracklet) in active.enumerated() where tracklet.height > 0 {
            let elapsed = max(0, timestamp - tracklet.lastTimestamp)
            let radius = configuration.matchRadiusBodyHeights + configuration.maximumSpeedBodyHeightsPerSecond * elapsed
            let predicted = tracklet.predictedCenter(at: timestamp, configuration: configuration)
            for (measurementIndex, measurement) in measurements.enumerated() {
                let ratio = min(measurement.height, tracklet.height) / max(measurement.height, tracklet.height)
                guard ratio >= heightRatio else { continue }
                let distance = measurement.center.distance(to: predicted) / tracklet.height
                guard distance <= radius else { continue }
                pairs.append(Pair(tracklet: trackletIndex, measurement: measurementIndex, distance: distance))
            }
        }
        return pairs.sorted { a, b in
            if a.distance != b.distance { return a.distance < b.distance }
            if a.tracklet != b.tracklet { return a.tracklet < b.tracklet }
            return a.measurement < b.measurement
        }
    }
}
