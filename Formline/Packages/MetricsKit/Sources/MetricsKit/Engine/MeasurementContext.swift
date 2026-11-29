import Core
import Foundation

/// A step together with the reference axes of its pass.
struct PlacedStep: Sendable {
    let step: Step
    let pass: PassGeometry
}

/// Everything a calculator may read: the clip, the gait analysis, the aligned tracks, the per-pass axes and the
/// quantities several rows share (speed, step timing).
struct MeasurementContext: Sendable {
    let capture: CaptureMetadata
    let gait: GaitAnalysis
    let profile: RunnerProfile
    let catalog: BandsCatalog
    let series: PoseSeries
    let passes: [PassGeometry]
    let conditions: MeasurementConditions
    let speed: SpeedEstimate
    let cadence: CadenceEstimate
    let settings: MetricsEngine.Settings

    init(input: MetricsInput, catalog: BandsCatalog, settings: MetricsEngine.Settings) {
        capture = input.capture
        gait = input.gait
        profile = input.profile
        self.catalog = catalog
        self.settings = settings
        let series = PoseSeries(smoothed: input.smoothedTrack, raw: input.rawTrack, rejectedFrameIndices: input.gait.rejectedFrameIndices)
        self.series = series
        let passes = input.gait.passes.compactMap { PassGeometry(pass: $0, gravityDown: input.capture.gravityDown) }
        self.passes = passes
        let speed = SpeedEstimator.estimate(capture: input.capture, gait: input.gait, series: series, passes: passes)
        self.speed = speed
        cadence = CadenceEstimator.estimate(gait: input.gait)
        conditions = MeasurementConditions(capture: input.capture, gait: input.gait, track: input.smoothedTrack, flags: input.flags,
                                           speedMetersPerSecond: speed.metersPerSecond)
    }

    // MARK: - Steps

    func geometry(forPass index: Int) -> PassGeometry? {
        passes.first { $0.index == index }
    }

    /// Valid steps of both feet, with their pass.
    var validSteps: [PlacedStep] {
        gait.steps.compactMap { step in
            guard step.isValid, let pass = geometry(forPass: step.passIndex) else { return nil }
            return PlacedStep(step: step, pass: pass)
        }
    }

    /// Valid steps of the leg facing the camera in their pass. Angle metrics use these and only these:
    /// far-leg steps count for cadence and timing, never for angles (spec §4.6.5).
    var nearSideSteps: [PlacedStep] {
        validSteps.filter { $0.step.isNearSide && $0.pass.nearSide == $0.step.side }
    }

    /// Step length in cm: speed ÷ (cadence / 60).
    var stepLengthCm: Double? {
        guard let speed = speed.metersPerSecond, let cadence = cadence.stepsPerMinute, cadence > 0 else { return nil }
        return 100 * speed / (cadence / 60)
    }

    // MARK: - Curves

    /// One quantity sampled over every frame of every pass, keyed by pass index.
    /// - Parameter lowPass: add the zero-phase Butterworth low-pass (angle curves); otherwise the values are the
    ///   1-€-smoothed track's, untouched.
    func curves(lowPass: Bool, quantity: (PassGeometry, Int) -> Double?) -> [Int: SampledCurve] {
        var result: [Int: SampledCurve] = [:]
        for pass in passes {
            guard let frames = pass.frames(in: series.count) else { continue }
            var times: [TimeInterval] = []
            var samples: [Double?] = []
            times.reserveCapacity(frames.count)
            samples.reserveCapacity(frames.count)
            for index in frames {
                guard let time = series.timestamp(index) else { continue }
                times.append(time)
                samples.append(quantity(pass, index))
            }
            var curve = SampledCurve(times: times, samples: samples, nominalFPS: series.nominalFPS)
            if lowPass {
                curve = curve.lowPassed(designCutoffHz: AngleFilter.designCutoffHz(for: conditions.fpsTier), order: AngleFilter.order)
            }
            result[pass.index] = curve
        }
        return result
    }

    // MARK: - Confidence helpers

    /// Mean confidence of `joints` in a critical frame, or `nil` when any of them is below the spec's floor for
    /// critical frames (§4.6.4: 0.3) — the step is then not used for this metric.
    func criticalConfidence(of joints: [JointName], at frameIndex: Int) -> Double? {
        let confidence = series.confidence(of: joints, at: frameIndex)
        return confidence.minimum >= settings.minimumCriticalConfidence ? confidence.mean : nil
    }
}

/// Running sums for the things every per-step calculator collects.
struct StepAccumulator: Sendable {
    private(set) var samples: [Double] = []
    private(set) var confidences: [Double] = []

    mutating func add(_ sample: Double, confidence: Double) {
        guard sample.isFinite else { return }
        samples.append(sample)
        confidences.append(confidence)
    }

    var count: Int { samples.count }
    var meanConfidence: Double { Stats.mean(confidences) ?? 0 }
}
