import Core
import Foundation

/// The reference axes of one pass of the runner through the frame.
///
/// "Vertical" is along `CaptureMetadata.gravityDown`; "forward" is perpendicular to gravity, signed by the pass's
/// travel direction. The raw image axes are never used: a tilted phone must not tilt the measurement.
struct PassGeometry: Sendable, Equatable {
    let pass: RunPass
    /// Unit vector pointing at the ground, image space.
    let down: Vector2
    /// Unit vector along the direction of travel, image space.
    let forward: Vector2

    /// `nil` when gravity is unusable (zero, non-finite, or lying along the image x-axis).
    init?(pass: RunPass, gravityDown: Vector2) {
        guard let forward = Angles.forwardAxis(gravityDown: gravityDown, direction: pass.direction) else { return nil }
        self.pass = pass
        self.down = gravityDown.normalized
        self.forward = forward
    }

    var index: Int { pass.index }
    var nearSide: BodySide? { pass.nearSide }

    /// Position along travel, pixels (larger = further forward).
    func along(_ point: Vector2) -> Double { point.dot(forward) }

    /// Height, pixels (larger = higher above the ground).
    func height(_ point: Vector2) -> Double { 0 - point.dot(down) }

    /// Frame positions of this pass that exist in a track of `count` frames.
    func frames(in count: Int) -> ClosedRange<Int>? {
        let lower = max(0, pass.firstFrameIndex)
        let upper = min(count - 1, pass.lastFrameIndex)
        return lower <= upper ? lower...upper : nil
    }
}

/// The zero-phase Butterworth low-pass applied to angle curves (spec §4.6: "6–8 Hz at ≥ 120 fps; implement via
/// filtfilt").
///
/// **Convention.** `cutoffHz(for:)` is the frequency at which the finished forward–backward filter is 3 dB down.
/// `SignalProcessing.butterworthLowPassFiltFilt` takes the single-pass design cutoff (−6 dB after both passes),
/// so the value passed to it is `cutoff ÷ 0.802` for the second-order filter used here (contract B6).
///
/// **Cutoff per frame-rate tier.**
///
/// | tier | −3 dB cutoff | why |
/// |---|---|---|
/// | 240 fps | 8 Hz | top of the spec's 6–8 Hz range: joint-angle content of running reaches about 8 Hz, and the angles read AT initial contact sit on a sharp change of slope that a lower cutoff rounds off |
/// | 120 fps | 8 Hz | the signal is the same; only the sampling changed, so the cutoff stays |
/// | 60 fps | 8 Hz | the spec is silent below 120 fps; the same cutoff keeps values comparable across frame rates (Nyquist is 30 Hz, so 8 Hz is still well resolved) |
/// | below 60 fps | 6 Hz | at 30 fps a stance has only 6–8 samples; a slightly lower cutoff is used because the filter can no longer separate noise from signal above it |
enum AngleFilter {
    static let order = 2
    /// Ratio between the −3 dB frequency of the forward–backward filter and the single-pass design cutoff (order 2).
    static let zeroPhaseCorrection = 0.802

    static func cutoffHz(for tier: FPSTier) -> Double {
        switch tier {
        case .fps240, .fps120, .fps60: 8
        case .below60: 6
        }
    }

    static func designCutoffHz(for tier: FPSTier) -> Double {
        cutoffHz(for: tier) / zeroPhaseCorrection
    }
}
