import Core
import Foundation

/// The smoothing of a value read AT a gait event (initial contact): a small Savitzky–Golay window on top of the
/// 1-€-smoothed keypoints — the treatment spec §4.6.1 gives events ("a small Savitzky–Golay window (no phase shift)").
///
/// **Why not the 8 Hz low-pass.** Around initial contact the knee and shank change direction within a few
/// hundredths of a second. An 8 Hz low-pass averages across that corner and pulls the value at the instant of
/// contact toward what happens after it. On the synthetic runner (exact events, no noise) knee flexion at contact
/// then reads up to 3.6° high at 240 fps and 4.6° at 60 fps — more than its 3° MDC, and enough to hide a stiff
/// landing — against 1.5° and 3.0° with this window. With detector noise the low-pass is no better either. A
/// quadratic Savitzky–Golay fit over about 35 ms stays much closer to such a corner and still averages the noise.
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
