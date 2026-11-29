import Core
import Foundation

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
