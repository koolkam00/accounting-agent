import Core
import Foundation
import FormlineResources
import TestSupport
import XCTest
@testable import MetricsKit

/// Shared fixtures for the MetricsKit suites.
enum Fixtures {
    /// The real `Resources/Bands/bands.json`.
    static func catalog(file: StaticString = #filePath, line: UInt = #line) throws -> BandsCatalog {
        try BandsCatalog.decode(FormlineResources.data(for: .bands))
    }

    static func evidence() throws -> EvidenceLibrary {
        try EvidenceLibrary.decode(FormlineResources.data(for: .evidence))
    }
}

/// Builds what GaitKit would hand to MetricsKit, straight from a synthetic clip's ground truth
/// (events → steps → passes). MetricsKit must not depend on GaitKit, and using exact events isolates the
/// metric calculators from event-detection error.
enum GaitFromTruth {
    /// - Parameters:
    ///   - scaleMethod: `nil` leaves the analysis without a scale.
    ///   - suppliesSpeed: attach the true speed as GaitKit would; otherwise MetricsKit has to work it out.
    static func analysis(for run: SyntheticRun, scaleMethod: ScaleMethod? = .standingHeight, suppliesSpeed: Bool = false) -> GaitAnalysis {
        let truth = run.truth
        let frames = run.track.frames
        // Confidence of the keypoints that would have decided each event: the foot of that side in the event frame.
        func decided(_ event: GaitEvent) -> GaitEvent {
            var copy = event
            guard event.frameIndex >= 0, event.frameIndex < frames.count else { return copy }
            let frame = frames[event.frameIndex]
            var joints: [JointName] = [.ankle(event.side)]
            if run.track.hasFootKeypoints { joints += event.kind == .initialContact ? [.heel(event.side)] : [.bigToe(event.side)] }
            copy.keypointConfidence = joints.map { frame.confidence($0) }.min() ?? 0
            return copy
        }
        let events = truth.events.map(decided)
        var steps: [Step] = []
        for pass in truth.passes {
            let inPass = events.filter { pass.contains(frameIndex: $0.frameIndex) }
            let contacts = inPass.filter { $0.kind == .initialContact }.sorted { $0.time < $1.time }
            let toeOffs = inPass.filter { $0.kind == .toeOff }.sorted { $0.time < $1.time }
            for (position, contact) in contacts.enumerated() {
                let later = contacts[(position + 1)...]
                let nextSame = later.first { $0.side == contact.side }
                let nextOther = later.first { $0.side != contact.side }
                let toeOff = toeOffs.first { $0.side == contact.side && $0.time > contact.time && $0.time < (nextSame?.time ?? .infinity) }
                steps.append(Step(index: steps.count, passIndex: pass.index, side: contact.side, isNearSide: contact.side == pass.nearSide,
                                  initialContact: contact, toeOff: toeOff, nextContralateralContact: nextOther,
                                  nextIpsilateralContact: nextSame))
            }
        }
        let scale = scaleMethod.map { ScaleEstimate(metersPerPixel: truth.metersPerPixel, method: $0, relativeUncertainty: 0.03) }
        return GaitAnalysis(events: events, steps: steps, passes: truth.passes, scale: scale,
                            speedMetersPerSecond: suppliesSpeed ? truth.values[.speed] : nil,
                            speedSource: suppliesSpeed ? (run.config.environment == .treadmill ? .treadmillEntered : .overgroundTracked) : nil,
                            legLengthPixels: legLengthPixels(run), rejectedFrameIndices: [], usedFootKeypoints: run.track.hasFootKeypoints)
    }

    /// Median thigh + shank of the first pass's near leg, pixels.
    static func legLengthPixels(_ run: SyntheticRun) -> Double? {
        let side = run.truth.passes.first?.nearSide ?? .right
        let lengths: [Double] = run.cleanTrack.frames.compactMap { frame in
            guard let hip = frame.position(.hip(side)), let knee = frame.position(.knee(side)), let ankle = frame.position(.ankle(side)) else { return nil }
            return hip.distance(to: knee) + knee.distance(to: ankle)
        }
        return Stats.median(lengths)
    }
}

/// A stand-in for PoseKit's `PoseSmoother`: per joint, per coordinate, the zero-phase 1-€ filter with the
/// recommended tuning for the clip's frame rate, restarted at every gap (pass boundary). Frames keep their place.
enum TestSmoother {
    static func smooth(_ track: PoseTrack, legLengthPixels: Double?) -> PoseTrack {
        guard let legLengthPixels, legLengthPixels > 0, !track.frames.isEmpty else { return track }
        var frames = track.frames
        // Stretches of frames with no gap longer than a quarter of a second.
        var stretches: [Range<Int>] = []
        var start = 0
        for index in 1..<frames.count where frames[index].timestamp - frames[index - 1].timestamp > 0.25 {
            stretches.append(start..<index)
            start = index
        }
        stretches.append(start..<frames.count)
        for stretch in stretches {
            for joint in JointName.allCases {
                let present = stretch.filter { track.frames[$0].joints[joint] != nil }
                guard present.count >= 2 else { continue }
                let times = present.map { track.frames[$0].timestamp }
                let xs = OneEuroFilter.smooth(present.compactMap { track.frames[$0].joints[joint]?.x }, timestamps: times,
                                              fps: track.nominalFPS, signalUnitsPerLegLength: legLengthPixels, mode: .zeroPhase)
                let ys = OneEuroFilter.smooth(present.compactMap { track.frames[$0].joints[joint]?.y }, timestamps: times,
                                              fps: track.nominalFPS, signalUnitsPerLegLength: legLengthPixels, mode: .zeroPhase)
                for (offset, index) in present.enumerated() {
                    frames[index].joints[joint]?.x = xs[offset]
                    frames[index].joints[joint]?.y = ys[offset]
                }
            }
        }
        return PoseTrack(frames: frames, nominalFPS: track.nominalFPS, imageSize: track.imageSize,
                         hasFootKeypoints: track.hasFootKeypoints, source: track.source)
    }
}

/// One synthetic clip run through the engine.
struct Scenario {
    var run: SyntheticRun
    var gait: GaitAnalysis
    var input: MetricsInput
    var values: [MetricID: MetricValue]

    /// - Parameter adjust: last-minute changes to the input (capture flags, baseline, …).
    init(_ config: SyntheticRunnerConfig, catalog: BandsCatalog, scaleMethod: ScaleMethod? = .standingHeight, suppliesSpeed: Bool = false,
         flags: FeatureFlags = .defaults, settings: MetricsEngine.Settings = MetricsEngine.Settings(), smooths: Bool = true,
         adjust: (inout MetricsInput) -> Void = { _ in }) throws {
        run = try SyntheticRunner(config: config).generate()
        gait = GaitFromTruth.analysis(for: run, scaleMethod: scaleMethod, suppliesSpeed: suppliesSpeed)
        let smoothed = smooths ? TestSmoother.smooth(run.track, legLengthPixels: gait.legLengthPixels) : run.track
        var input = MetricsInput(rawTrack: run.track, smoothedTrack: smoothed, gait: gait, capture: run.capture, profile: run.profile, flags: flags)
        adjust(&input)
        self.input = input
        let computed = MetricsEngine(bands: catalog, settings: settings).compute(input)
        values = Dictionary(uniqueKeysWithValues: computed.map { ($0.metric, $0) })
    }

    func value(_ metric: MetricID) -> MetricValue? { values[metric] }
    func number(_ metric: MetricID) -> Double? { values[metric]?.value }
    func tier(_ metric: MetricID) -> ConfidenceTier? { values[metric]?.confidence.tier }
    func reasons(_ metric: MetricID) -> [ConfidenceReason] { values[metric]?.confidence.reasons ?? [] }
    func truth(_ metric: MetricID) -> Double? { run.truth.values[metric] }
    /// Measured − true.
    func error(_ metric: MetricID) -> Double? {
        guard let measured = number(metric), let truth = truth(metric) else { return nil }
        return measured - truth
    }
}

extension SyntheticRunnerConfig {
    /// A copy shortened to keep the suites quick (the gait is periodic).
    func clip(fps: Double, seconds: Double = 6) -> SyntheticRunnerConfig {
        var copy = self
        copy.fps = fps
        copy.durationSeconds = seconds
        return copy
    }

    /// The same runner outdoors: out-and-back, two passes.
    var outdoors: SyntheticRunnerConfig {
        var copy = self
        copy.environment = .outdoor
        copy.passCount = 2
        copy.alternatingDirections = true
        copy.durationSeconds = 9
        return copy
    }
}

/// A calculator that reports fixed per-step values, to drive the engine's rules to exact thresholds.
struct StubCalculator: MetricCalculator {
    var samples: [MetricID: [Double]]
    var keypointConfidence = 0.95

    var metrics: [MetricID] { MetricID.allCases.filter { samples[$0] != nil } }

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        metrics.map { metric in
            var measurement = RawMeasurement(metric: metric)
            measurement.samples = samples[metric] ?? []
            measurement.validStepCount = measurement.samples.count
            measurement.keypointConfidence = keypointConfidence
            measurement.hipConfidence = keypointConfidence
            measurement.shoulderConfidence = keypointConfidence
            return measurement
        }
    }
}
