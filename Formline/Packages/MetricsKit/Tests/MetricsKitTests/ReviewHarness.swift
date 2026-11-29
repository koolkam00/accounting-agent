import Core
import Foundation
import FormlineResources
import TestSupport
import XCTest
@testable import MetricsKit

/// A second, separately written route from a synthetic clip to the engine and to reference values.
///
/// It shares no helper with `SyntheticSupport` (the first author's route): the gait analysis, the smoothing
/// stand-in and the reference values are all built again here, from the definitions in spec §4.2 and §4.6 and
/// with explicit trigonometry rather than `Core.Angles`. Two routes that agree are evidence; one route agreeing
/// with itself is not.
enum ReviewHarness {
    static func bands() throws -> BandsCatalog {
        try BandsCatalog.decode(FormlineResources.data(for: .bands))
    }

    // MARK: - Gait analysis from ground truth

    /// What changes between "exact events" and what GaitKit would hand over.
    struct GaitOptions {
        var scaleMethod: ScaleMethod? = .standingHeight
        /// GaitKit attaches a speed (belt speed, or hip travel through the scale).
        var suppliesSpeed = true
        /// Apply GaitKit's §4.6.4 rejections: critical keypoint confidence < 0.3 and the central 70 % of the frame.
        var appliesRejections = false
        /// Seconds added to every initial contact and toe-off (a constant detection bias).
        var eventTimeShift: TimeInterval = 0
        /// Remove the n-th initial contact (in time order) of the far leg of the first pass, as a missed detection.
        var missingFarContact: Int?
    }

    /// Steps, passes, scale and speed as GaitKit builds them (`StepBuilder`): every contact is linked to the next
    /// contact of the other foot and of the same foot within its pass; a contralateral contact that only comes
    /// after the same foot has landed again is not linked.
    static func gait(for run: SyntheticRun, options: GaitOptions = GaitOptions()) -> GaitAnalysis {
        let frames = run.track.frames
        let hasFoot = run.track.hasFootKeypoints
        let halfFrame = 0.5 / run.config.fps
        var steps: [Step] = []
        var events: [GaitEvent] = []
        for pass in run.truth.passes {
            guard frames.indices.contains(pass.firstFrameIndex), frames.indices.contains(pass.lastFrameIndex) else { continue }
            let start = frames[pass.firstFrameIndex].timestamp - halfFrame
            let end = frames[pass.lastFrameIndex].timestamp + halfFrame
            func prepared(_ event: GaitEvent) -> GaitEvent {
                var copy = event
                copy.time += options.eventTimeShift
                let frame = frames[min(max(event.frameIndex, 0), frames.count - 1)]
                let joint: JointName
                switch event.kind {
                case .initialContact: joint = hasFoot ? .heel(event.side) : .ankle(event.side)
                case .toeOff: joint = hasFoot ? .bigToe(event.side) : .ankle(event.side)
                }
                copy.keypointConfidence = frame.confidence(joint)
                return copy
            }
            let inPass = run.truth.events.filter { $0.time >= start && $0.time <= end }.map(prepared)
            var contacts = inPass.filter { $0.kind == .initialContact }.sorted { $0.time < $1.time }
            let toeOffs = inPass.filter { $0.kind == .toeOff }.sorted { $0.time < $1.time }
            if let missing = options.missingFarContact, pass.index == run.truth.passes.first?.index {
                let far = contacts.enumerated().filter { $0.element.side != pass.nearSide }.map(\.offset)
                if far.indices.contains(missing) { contacts.remove(at: far[missing]) }
            }
            for (position, contact) in contacts.enumerated() {
                var nextSame: GaitEvent?
                var nextOther: GaitEvent?
                for later in contacts[(position + 1)...] {
                    if later.side == contact.side, nextSame == nil { nextSame = later }
                    if later.side != contact.side, nextOther == nil { nextOther = later }
                }
                if let other = nextOther, let same = nextSame, other.time > same.time { nextOther = nil }
                let limit = nextSame?.time ?? .infinity
                let toeOff = toeOffs.first { $0.side == contact.side && $0.time > contact.time && $0.time < limit }
                var step = Step(index: steps.count, passIndex: pass.index, side: contact.side, isNearSide: contact.side == pass.nearSide,
                                initialContact: contact, toeOff: toeOff, nextContralateralContact: nextOther,
                                nextIpsilateralContact: nextSame)
                if options.appliesRejections {
                    step.rejection = rejection(of: step, frames: frames, imageWidth: run.track.imageSize.width, hasFoot: hasFoot)
                }
                steps.append(step)
                events.append(contact)
                if let toeOff { events.append(toeOff) }
            }
        }
        events.sort { $0.time < $1.time }
        let scale = options.scaleMethod.map { ScaleEstimate(metersPerPixel: run.truth.metersPerPixel, method: $0, relativeUncertainty: 0.03) }
        let speed = options.suppliesSpeed ? run.truth.values[.speed] : nil
        let source: SpeedSource? = options.suppliesSpeed ? (run.config.environment == .treadmill ? .treadmillEntered : .overgroundTracked) : nil
        return GaitAnalysis(events: events, steps: steps, passes: run.truth.passes, scale: scale, speedMetersPerSecond: speed,
                            speedSource: source, legLengthPixels: nil, rejectedFrameIndices: [], usedFootKeypoints: hasFoot)
    }

    /// GaitKit's spec §4.6.4 rules, in its order: low critical confidence, outside the central 70 %, no toe-off.
    private static func rejection(of step: Step, frames: [PoseFrame], imageWidth: Double, hasFoot: Bool) -> StepRejection? {
        var critical: [(GaitEvent, JointName)] = [(step.initialContact, hasFoot ? .heel(step.side) : .ankle(step.side))]
        if let toeOff = step.toeOff { critical.append((toeOff, hasFoot ? .bigToe(step.side) : .ankle(step.side))) }
        if critical.contains(where: { $0.0.keypointConfidence < 0.3 }) { return .lowKeypointConfidence }
        let margin = 0.15 * imageWidth
        for (event, joint) in critical {
            guard frames.indices.contains(event.frameIndex), let foot = frames[event.frameIndex].position(joint) else { continue }
            if foot.x < margin || foot.x > imageWidth - margin { return .outsideCentralFrame }
        }
        return step.toeOff == nil ? .incompleteStance : nil
    }

    // MARK: - Smoothing stand-in

    /// PoseKit's `PoseSmoother` as its documentation describes it, written out with the filter's own update call:
    /// per pass, per joint and coordinate, a forward and a backward pass of the 1-€ filter with the tuning
    /// recommended for the frame rate, scaled by the pass's leg length in pixels.
    static func smoothed(_ track: PoseTrack) -> PoseTrack {
        var frames = track.frames
        guard frames.count > 1 else { return track }
        let gap = max(0.1, 3.5 / track.nominalFPS)
        var boundaries = [0]
        for index in 1..<frames.count where frames[index].timestamp - frames[index - 1].timestamp > gap { boundaries.append(index) }
        boundaries.append(frames.count)
        for (lower, upper) in zip(boundaries, boundaries.dropFirst()) {
            var legs: [Double] = []
            for index in lower..<upper {
                for side in BodySide.allCases {
                    guard let hip = frames[index].position(.hip(side)), let knee = frames[index].position(.knee(side)),
                          let ankle = frames[index].position(.ankle(side)) else { continue }
                    legs.append(hip.distance(to: knee) + knee.distance(to: ankle))
                }
            }
            guard let legLength = Stats.median(legs), legLength > 0 else { continue }
            let parameters = OneEuroFilter.Parameters.recommended(fps: track.nominalFPS, mode: .zeroPhase)
                .scaled(forSignalUnitsPerLegLength: legLength)
            for joint in JointName.allCases {
                let present = (lower..<upper).filter { track.frames[$0].joints[joint] != nil }
                guard present.count > 1 else { continue }
                for keyPath in [\Keypoint.x, \Keypoint.y] {
                    var values: [Double] = present.map { track.frames[$0].joints[joint]?[keyPath: keyPath] ?? 0 }
                    var forward = OneEuroFilter(parameters: parameters)
                    for (offset, index) in present.enumerated() {
                        values[offset] = forward.filter(values[offset], timestamp: track.frames[index].timestamp)
                    }
                    var backward = OneEuroFilter(parameters: parameters)
                    for (offset, index) in present.enumerated().reversed() {
                        values[offset] = backward.filter(values[offset], timestamp: -track.frames[index].timestamp)
                    }
                    for (offset, index) in present.enumerated() { frames[index].joints[joint]?[keyPath: keyPath] = values[offset] }
                }
            }
        }
        var copy = track
        copy.frames = frames
        return copy
    }

    // MARK: - Running the engine

    struct Outcome {
        var run: SyntheticRun
        var gait: GaitAnalysis
        var values: [MetricID: MetricValue]
        var ordered: [MetricValue]

        func value(_ metric: MetricID) -> Double? { values[metric]?.value }
        func tier(_ metric: MetricID) -> ConfidenceTier { values[metric]?.confidence.tier ?? .notReported }
        func truth(_ metric: MetricID) -> Double? { run.truth.values[metric] }
        /// Measured − true; `nil` when either is missing.
        func error(_ metric: MetricID) -> Double? {
            guard let measured = value(metric), let truth = truth(metric) else { return nil }
            return measured - truth
        }
    }

    static func measure(_ config: SyntheticRunnerConfig, bands: BandsCatalog, gait options: GaitOptions = GaitOptions(),
                        smooths: Bool = true, settings: MetricsEngine.Settings = MetricsEngine.Settings(), flags: FeatureFlags = .defaults,
                        adjust: (inout MetricsInput) -> Void = { _ in }) throws -> Outcome {
        let run = try SyntheticRunner(config: config).generate()
        let gait = gait(for: run, options: options)
        var input = MetricsInput(rawTrack: run.track, smoothedTrack: smooths ? smoothed(run.track) : run.track, gait: gait,
                                 capture: run.capture, profile: run.profile, flags: flags)
        adjust(&input)
        let ordered = MetricsEngine(bands: bands, settings: settings).compute(input)
        return Outcome(run: run, gait: input.gait, values: Dictionary(uniqueKeysWithValues: ordered.map { ($0.metric, $0) }), ordered: ordered)
    }

    // MARK: - Clip shapes

    /// A clip of this runner: treadmill for `seconds`, or outdoors out-and-back across the frame.
    static func clip(_ base: SyntheticRunnerConfig, fps: Double, environment: CaptureEnvironment, direction: TravelDirection = .leftToRight,
                     rollDegrees: Double = 0, foot: Bool = true, seconds: Double = 5) -> SyntheticRunnerConfig {
        var config = base
        config.fps = fps
        config.environment = environment
        config.cameraRollDegrees = rollDegrees
        config.includeFootKeypoints = foot
        config.firstPassDirection = direction
        config.treadmillNearSide = direction == .leftToRight ? .right : .left
        switch environment {
        case .treadmill:
            config.durationSeconds = seconds
        case .outdoor:
            config.passCount = 2
            config.alternatingDirections = true
            config.durationSeconds = config.leadInSeconds + 2 * (10 / config.speedMetersPerSecond) + config.gapSeconds + 0.5
        }
        return config
    }
}

/// Reference values measured straight from the noise-free pixels of a synthetic clip, with nothing but the spec's
/// wording and school trigonometry: no `Core.Angles`, no curve grid, no filter. Linear interpolation between the
/// two frames around each exact event time.
///
/// This is the "different route" for conventions: sign (forward lean, ankle ahead and landing ahead of the hips
/// are positive in BOTH travel directions and under camera roll), units, and `flexion = 180° − included angle`.
struct DirectReference {
    let run: SyntheticRun
    private let frames: [PoseFrame]
    private let times: [TimeInterval]

    init(run: SyntheticRun) {
        self.run = run
        frames = run.cleanTrack.frames
        times = frames.map(\.timestamp)
    }

    private struct Axes {
        var down: Vector2
        var forward: Vector2
        var up: Vector2 { Vector2(x: -down.x, y: -down.y) }
    }

    /// Gravity is `(−sin r, cos r)` for a camera rolled by `r`; "horizontal towards image-right" is `(cos r, sin r)`.
    private func axes(for pass: RunPass) -> Axes {
        let gravity = run.capture.gravityDown
        let roll = atan2(-gravity.x, gravity.y)
        let sign: Double = pass.direction == .leftToRight ? 1 : -1
        return Axes(down: Vector2(x: -sin(roll), y: cos(roll)), forward: Vector2(x: sign * cos(roll), y: sign * sin(roll)))
    }

    private func position(_ joint: JointName, at time: TimeInterval) -> Vector2? {
        guard let first = times.first, let last = times.last, time >= first - 1e-9, time <= last + 1e-9 else { return nil }
        var low = 0
        var high = times.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if times[middle] <= time { low = middle } else { high = middle }
        }
        guard let a = frames[low].position(joint) else { return nil }
        guard high != low, times[high] > times[low] else { return a }
        // Never interpolate across the gap between two passes.
        guard times[high] - times[low] < 1.5 / run.config.fps, let b = frames[high].position(joint) else {
            return abs(time - times[low]) < 1e-9 ? a : nil
        }
        let t = (time - times[low]) / (times[high] - times[low])
        return Vector2(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y))
    }

    private func midpoint(_ a: JointName, _ b: JointName, at time: TimeInterval) -> Vector2? {
        guard let p = position(a, at: time), let q = position(b, at: time) else { return nil }
        return Vector2(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
    }

    private func degrees(_ radians: Double) -> Double { radians * 180 / Double.pi }

    private func kneeFlexion(_ side: BodySide, at time: TimeInterval) -> Double? {
        guard let hip = position(.hip(side), at: time), let knee = position(.knee(side), at: time),
              let ankle = position(.ankle(side), at: time) else { return nil }
        let u = Vector2(x: hip.x - knee.x, y: hip.y - knee.y)
        let v = Vector2(x: ankle.x - knee.x, y: ankle.y - knee.y)
        let cosine = (u.x * v.x + u.y * v.y) / (u.length * v.length)
        return 180 - degrees(acos(min(1, max(-1, cosine))))
    }

    private func sampleTimes(from start: TimeInterval, to end: TimeInterval) -> [TimeInterval] {
        [start] + times.filter { $0 > start && $0 < end } + [end]
    }

    /// Canonical units, same keys as `SyntheticGroundTruth.values`.
    func values() -> [MetricID: Double] {
        let centimetersPerPixel = run.truth.metersPerPixel * 100
        let legLengthCm = run.profile.legLengthCm ?? 0
        var landing: [Double] = []
        var shank: [Double] = []
        var kneeAtContact: [Double] = []
        var peakKnee: [Double] = []
        var lean: [Double] = []
        var strike: [Double] = []
        var bounce: [Double] = []
        var contactTimes: [Double] = []
        var dutyFactors: [Double] = []
        var stepCount = 0
        var stepSeconds = 0.0
        var travel = 0.0
        var travelSeconds = 0.0

        for pass in run.truth.passes {
            let axes = axes(for: pass)
            let trackFrames = run.track.frames
            guard trackFrames.indices.contains(pass.firstFrameIndex), trackFrames.indices.contains(pass.lastFrameIndex) else { continue }
            let start = trackFrames[pass.firstFrameIndex].timestamp
            let end = trackFrames[pass.lastFrameIndex].timestamp
            let halfFrame = 0.5 / run.config.fps
            let inPass = run.truth.events.filter { $0.time >= start - halfFrame && $0.time <= end + halfFrame }
            let contacts = inPass.filter { $0.kind == .initialContact }.sorted { $0.time < $1.time }
            let toeOffs = inPass.filter { $0.kind == .toeOff }.sorted { $0.time < $1.time }

            if let first = contacts.first, let last = contacts.last, contacts.count >= 2 {
                stepCount += contacts.count - 1
                stepSeconds += last.time - first.time
            }
            if let a = midpoint(.leftHip, .rightHip, at: start), let b = midpoint(.leftHip, .rightHip, at: end), end > start {
                travel += ((b.x - a.x) * axes.forward.x + (b.y - a.y) * axes.forward.y) * run.truth.metersPerPixel
                travelSeconds += end - start
            }

            for (position, contact) in contacts.enumerated() {
                let side = contact.side
                let later = contacts[(position + 1)...]
                let nextSame = later.first { $0.side == side }
                let toeOff = toeOffs.first { $0.side == side && $0.time > contact.time && $0.time < (nextSame?.time ?? .infinity) }
                if let toeOff {
                    contactTimes.append((toeOff.time - contact.time) * 1000)
                    if let nextSame { dutyFactors.append(100 * (toeOff.time - contact.time) / (nextSame.time - contact.time)) }
                }
                if let next = later.first {
                    let heights: [Double] = sampleTimes(from: contact.time, to: next.time).compactMap { time in
                        midpoint(.leftHip, .rightHip, at: time).map { $0.x * axes.up.x + $0.y * axes.up.y }
                    }
                    if let highest = heights.max(), let lowest = heights.min() { bounce.append((highest - lowest) * centimetersPerPixel) }
                }
                guard side == pass.nearSide else { continue }
                let time = contact.time
                if let hipMid = midpoint(.leftHip, .rightHip, at: time), let heel = self.position(.heel(side), at: time), legLengthCm > 0 {
                    let ahead = (heel.x - hipMid.x) * axes.forward.x + (heel.y - hipMid.y) * axes.forward.y
                    landing.append(100 * ahead * centimetersPerPixel / legLengthCm)
                }
                if let knee = self.position(.knee(side), at: time), let ankle = self.position(.ankle(side), at: time) {
                    let d = Vector2(x: ankle.x - knee.x, y: ankle.y - knee.y)
                    shank.append(degrees(atan2(d.x * axes.forward.x + d.y * axes.forward.y, d.x * axes.down.x + d.y * axes.down.y)))
                }
                if let flexion = kneeFlexion(side, at: time) { kneeAtContact.append(flexion) }
                if let heel = self.position(.heel(side), at: time), let toe = self.position(.bigToe(side), at: time) {
                    let sole = Vector2(x: toe.x - heel.x, y: toe.y - heel.y)
                    let pitch = degrees(atan2(sole.x * axes.up.x + sole.y * axes.up.y, sole.x * axes.forward.x + sole.y * axes.forward.y))
                    strike.append(pitch - (run.standingCalibration.standingFootAngle(side) ?? 0))
                }
                guard let toeOff else { continue }
                let stance = sampleTimes(from: time, to: toeOff.time)
                if let peak = stance.compactMap({ kneeFlexion(side, at: $0) }).max() { peakKnee.append(peak) }
                var area = 0.0
                var previous: (time: TimeInterval, value: Double)?
                var complete = true
                for sample in stance {
                    guard let hipMid = midpoint(.leftHip, .rightHip, at: sample),
                          let shoulderMid = midpoint(.leftShoulder, .rightShoulder, at: sample) else {
                        complete = false
                        break
                    }
                    let trunk = Vector2(x: shoulderMid.x - hipMid.x, y: shoulderMid.y - hipMid.y)
                    let angle = degrees(atan2(trunk.x * axes.forward.x + trunk.y * axes.forward.y, trunk.x * axes.up.x + trunk.y * axes.up.y))
                    if let previous { area += (angle + previous.value) / 2 * (sample - previous.time) }
                    previous = (sample, angle)
                }
                if complete, toeOff.time > time { lean.append(area / (toeOff.time - time)) }
            }
        }

        var result: [MetricID: Double] = [:]
        result[.footLandingDistance] = Stats.median(landing)
        result[.shankAngleAtIC] = Stats.median(shank)
        result[.kneeFlexionAtIC] = Stats.median(kneeAtContact)
        result[.peakStanceKneeFlexion] = Stats.median(peakKnee)
        result[.trunkLean] = Stats.median(lean)
        result[.footStrikeAngle] = Stats.median(strike)
        result[.verticalOscillation] = Stats.median(bounce)
        result[.groundContactTime] = Stats.median(contactTimes)
        result[.dutyFactor] = Stats.median(dutyFactors)
        let cadence: Double? = stepSeconds > 0 ? Double(stepCount) / stepSeconds * 60 : nil
        result[.cadence] = cadence
        let speed: Double? = run.config.environment == .treadmill
            ? run.capture.treadmillBeltSpeedMetersPerSecond
            : (travelSeconds > 0 ? travel / travelSeconds : nil)
        result[.speed] = speed
        if let speed, let cadence, cadence > 0 {
            let stepLength = 100 * speed / (cadence / 60)
            result[.stepLength] = stepLength
            if let oscillation = result[.verticalOscillation] { result[.verticalRatio] = 100 * oscillation / stepLength }
        }
        return result
    }
}
