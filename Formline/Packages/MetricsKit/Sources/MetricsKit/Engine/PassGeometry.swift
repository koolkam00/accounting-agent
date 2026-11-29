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

/// The zero-phase Butterworth low-pass applied to angle curves (spec §4.6: "For angle curves only, add a
/// zero-phase Butterworth low-pass (6–8 Hz at ≥ 120 fps; implement via filtfilt)").
///
/// **Where it is used.** For everything measured OVER a stretch of a curve: the peak of knee flexion over stance
/// (S5), the mean trunk lean over stance (S6) and the peak-to-trough of hip height over a step (S7). A maximum or
/// a range of a noisy curve is biased by the noise, which is what the low-pass is for. Values read AT an event
/// (S3, S4, S9 at initial contact) use `EventWindow` instead — see there for why.
///
/// **Convention.** `cutoffHz(for:)` is the frequency at which the finished forward–backward filter is 3 dB down.
/// `SignalProcessing.butterworthLowPassFiltFilt` takes the single-pass design cutoff (−6 dB after both passes),
/// so the value passed to it is `cutoff ÷ 0.802` for the second-order filter used here (contract B6).
///
/// **Cutoff per frame-rate tier.**
///
/// | tier | −3 dB cutoff | why |
/// |---|---|---|
/// | 240 fps | 8 Hz | top of the spec's 6–8 Hz range: the stance-phase knee and hip curves have content up to about 8 Hz, and a lower cutoff flattens their peaks |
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

/// The smoothing of a value read AT a gait event (initial contact): a small Savitzky–Golay window on top of the
/// 1-€-smoothed keypoints — the treatment spec §4.6.1 gives events ("a small Savitzky–Golay window (no phase shift)").
///
/// **Why not the 8 Hz low-pass.** Around initial contact the knee and shank change direction within a few
/// hundredths of a second. An 8 Hz low-pass averages across that corner and pulls the value at the instant of
/// contact toward what happens after it. On the synthetic runner (exact events, no noise) knee flexion at contact
/// then reads up to 3.6° high at 240 fps and 4.6° at 60 fps — more than its 3° MDC, and enough to hide a stiff
/// landing — against 1.5° and 3.1° with this window. With detector noise the low-pass is no better either. A
/// quadratic Savitzky–Golay fit follows a locally curved signal without that bias and still averages the noise.
///
/// **Window per frame-rate tier** (about 35 ms, quadratic):
///
/// | tier | samples | span |
/// |---|---|---|
/// | 240 fps | 9 | 33 ms |
/// | 120 fps | 5 | 33 ms |
/// | 60 fps and below | — | three samples of a quadratic fit change nothing, and five would span 67 ms; the 1-€ smoothing alone is used |
enum EventWindow {
    static let polynomialOrder = 2

    /// Window length in samples; `nil` = no extra smoothing.
    static func samples(for tier: FPSTier) -> Int? {
        switch tier {
        case .fps240: 9
        case .fps120: 5
        case .fps60, .below60: nil
        }
    }
}
