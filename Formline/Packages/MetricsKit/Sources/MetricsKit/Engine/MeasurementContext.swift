import Core
import Foundation

/// What is applied to a curve on top of the 1-€-smoothed keypoints.
enum CurveSmoothing: Sendable, Equatable {
    /// Nothing more.
    case none
    /// The zero-phase Butterworth low-pass of `AngleFilter`: for quantities measured OVER a stretch of the curve
    /// (a maximum, a mean, a range).
    case lowPass
    /// The small Savitzky–Golay window of `EventWindow`: for quantities read AT an event.
    case eventWindow
}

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

    /// Why a per-step quantity has no value at all: there were no usable steps, or there were steps but the
    /// keypoints it needs could not be read at any of them.
    func reasonsForNoSamples(nearSideOnly: Bool) -> [ConfidenceReason] {
        (nearSideOnly ? nearSideSteps : validSteps).isEmpty ? [.fewSteps] : [.lowKeypointConfidence]
    }

    /// Step length in cm: speed ÷ (cadence / 60).
    var stepLengthCm: Double? {
        guard let speed = speed.metersPerSecond, let cadence = cadence.stepsPerMinute, cadence > 0 else { return nil }
        return 100 * speed / (cadence / 60)
    }

    // MARK: - Curves

    /// One quantity sampled over every frame of every pass, keyed by pass index. Positions come from the
    /// 1-€-smoothed track; `smoothing` says what is added on top.
    func curves(smoothing: CurveSmoothing, quantity: (PassGeometry, Int) -> Double?) -> [Int: SampledCurve] {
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
            switch smoothing {
            case .none:
                break
            case .lowPass:
                curve = curve.lowPassed(designCutoffHz: AngleFilter.designCutoffHz(for: conditions.fpsTier), order: AngleFilter.order)
            case .eventWindow:
                if let window = EventWindow.samples(for: conditions.fpsTier) {
                    curve = curve.savitzkyGolaySmoothed(window: window, polynomialOrder: EventWindow.polynomialOrder)
                }
            }
            result[pass.index] = curve
        }
        return result
    }

    /// Smoothing for an angle read at initial contact (S3, S4, S9), as chosen in the settings.
    var contactAngleSmoothing: CurveSmoothing {
        switch settings.contactAngleSmoothing {
        case .eventWindow: .eventWindow
        case .lowPass: .lowPass
        }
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
