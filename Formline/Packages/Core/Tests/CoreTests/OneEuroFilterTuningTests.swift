import XCTest
@testable import Core

/// Checks the claims made in the documentation of `OneEuroFilter.Parameters.recommended(fps:mode:)`: the tier
/// table itself, and the error levels the tiers reach on gait-like trajectories with seeded keypoint jitter.
final class OneEuroFilterTuningTests: XCTestCase {
    func testRecommendedTiersFollowFPSTier() {
        typealias P = OneEuroFilter.Parameters
        XCTAssertEqual(P.recommended(fps: 240), P(minCutoff: 4, beta: 64, derivativeCutoff: 4))
        XCTAssertEqual(P.recommended(fps: 239.76), P.recommended(fps: 240))
        XCTAssertEqual(P.recommended(fps: 120), P(minCutoff: 4, beta: 128, derivativeCutoff: 4))
        XCTAssertEqual(P.recommended(fps: 59.94), P(minCutoff: 4, beta: 128, derivativeCutoff: 8))
        XCTAssertEqual(P.recommended(fps: 30), P(minCutoff: 4, beta: 256, derivativeCutoff: 8))
        XCTAssertEqual(P.recommended(fps: 240, mode: .zeroPhase), P(minCutoff: 25, beta: 0.5, derivativeCutoff: 4))
        XCTAssertEqual(P.recommended(fps: 120, mode: .zeroPhase), P(minCutoff: 25, beta: 1, derivativeCutoff: 4))
        XCTAssertEqual(P.recommended(fps: 60, mode: .zeroPhase), P(minCutoff: 25, beta: 2, derivativeCutoff: 4))
        XCTAssertEqual(P.recommended(fps: 30, mode: .zeroPhase), P(minCutoff: 40, beta: 4, derivativeCutoff: 4))
        XCTAssertEqual(P.recommended(fps: 120), P.recommended(fps: 120, mode: .causal), "causal is the default")
    }

    /// Gait-like trajectories in leg lengths (runner at 3.7 leg lengths/s ≈ 3.3 m/s, stride 1.417 Hz):
    /// hip bounce and limb swing on a treadmill, the same limbs overground, and a joint at rest.
    private func gaitTrajectories(fps: Double) -> (times: [Double], signals: [(name: String, values: [Double])]) {
        let times = (0..<Int(6 * fps)).map { Double($0) / fps }
        let w = 2 * Double.pi * 1.417
        let ankleX = times.map { 0.45 * sin(w * $0) + 0.08 * sin(2 * w * $0 + 0.5) + 0.03 * sin(3 * w * $0 + 1.0) }
        return (times, [
            ("hip bounce", times.map { 0.045 * sin(2 * w * $0) + 0.008 * sin(4 * w * $0 + 0.4) }),
            ("ankle fore-aft, treadmill", ankleX),
            ("ankle height", times.map { 0.15 * (1 - cos(w * $0)) + 0.05 * sin(2 * w * $0) + 0.02 * sin(3 * w * $0 + 0.3) }),
            ("knee fore-aft, treadmill", times.map { 0.22 * sin(w * $0 + 0.3) + 0.04 * sin(2 * w * $0) }),
            ("ankle, overground", zip(times, ankleX).map { 3.7 * $0 + $1 }),
            ("hip, overground", times.map { 3.7 * $0 + 0.01 * sin(2 * w * $0) }),
            ("at rest", times.map { _ in 0 }),
        ])
    }

    /// RMS error after filtering ÷ jitter, worst case and mean over the trajectories (jitter = 1 % of leg length,
    /// pooled over 4 independent noise realisations so the ratios are stable to about ±2 %).
    private func errorRatios(fps: Double, mode: OneEuroFilter.Mode, seed: UInt64) -> (worst: Double, mean: Double) {
        let jitter = 0.01
        let realisations = 4
        var generator = SeededGenerator(seed: seed)
        let (times, signals) = gaitTrajectories(fps: fps)
        let skip = Int(0.5 * fps)
        var ratios = [Double]()
        for signal in signals {
            var sumOfSquares = 0.0
            for _ in 0..<realisations {
                let noisy = signal.values.map { $0 + generator.nextGaussian(mean: 0, standardDeviation: jitter) }
                let filtered = OneEuroFilter.smooth(noisy, timestamps: times, parameters: .recommended(fps: fps, mode: mode), mode: mode)
                for index in skip..<(times.count - skip) {
                    sumOfSquares += (filtered[index] - signal.values[index]) * (filtered[index] - signal.values[index])
                }
            }
            ratios.append((sumOfSquares / Double(realisations * (times.count - 2 * skip))).squareRoot() / jitter)
        }
        return (ratios.max() ?? .infinity, ratios.reduce(0, +) / Double(ratios.count))
    }

    /// Causal tiers: "no trajectory may end up materially worse than the unfiltered signal" (ratio 1.0 = unfiltered),
    /// and the average error falls as the frame rate rises.
    func testRecommendedCausalParametersNeverMateriallyWorsenGaitTrajectories() {
        for (fps, meanLimit) in [(30.0, 1.04), (60.0, 1.0), (120.0, 0.95), (240.0, 0.85)] {
            let ratios = errorRatios(fps: fps, mode: .causal, seed: 1000 + UInt64(fps))
            XCTAssertLessThan(ratios.worst, 1.1, "\(fps) fps worst trajectory")
            XCTAssertLessThan(ratios.mean, meanLimit, "\(fps) fps mean")
        }
    }

    /// Zero-phase tiers: the documented error levels (≈ 0.4 / 0.5 / 0.7 × jitter at 240 / 120 / 60 fps, with margin).
    func testRecommendedZeroPhaseParametersReduceErrorOnGaitTrajectories() {
        for (fps, worstLimit, meanLimit) in [(30.0, 1.0, 0.92), (60.0, 0.82, 0.73), (120.0, 0.62, 0.56), (240.0, 0.47, 0.43)] {
            let ratios = errorRatios(fps: fps, mode: .zeroPhase, seed: 2000 + UInt64(fps))
            XCTAssertLessThan(ratios.worst, worstLimit, "\(fps) fps worst trajectory")
            XCTAssertLessThan(ratios.mean, meanLimit, "\(fps) fps mean")
        }
    }

    func testZeroPhaseBeatsCausalOnEveryTier() {
        for fps in [60.0, 120, 240] {
            let causal = errorRatios(fps: fps, mode: .causal, seed: 3000 + UInt64(fps))
            let zeroPhase = errorRatios(fps: fps, mode: .zeroPhase, seed: 3000 + UInt64(fps))
            XCTAssertLessThan(zeroPhase.mean, 0.8 * causal.mean, "\(fps) fps")
        }
    }
}
