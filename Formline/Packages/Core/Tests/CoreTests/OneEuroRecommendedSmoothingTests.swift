import XCTest
@testable import Core

/// Review tests for the one-call smoothing entry point, and a measurement of what goes wrong without it: the
/// recommended tables are in leg lengths, so applying them to pixel coordinates unscaled smooths nothing.
final class OneEuroRecommendedSmoothingTests: XCTestCase {
    /// An ankle of a runner on a treadmill filmed at 1080p: leg length 420 px, stride 1.4 Hz, with keypoint
    /// jitter of 1 % of leg length (4.2 px).
    private func ankleTrack(fps: Double, seed: UInt64) -> (times: [Double], clean: [Double], noisy: [Double]) {
        var generator = SeededGenerator(seed: seed)
        let times = (0..<Int(6 * fps)).map { Double($0) / fps }
        let w = 2 * Double.pi * 1.4
        let clean = times.map { 960 + 420 * (0.45 * sin(w * $0) + 0.08 * sin(2 * w * $0 + 0.5)) }
        let noisy = clean.map { $0 + generator.nextGaussian(mean: 0, standardDeviation: 4.2) }
        return (times, clean, noisy)
    }

    private func rmsError(_ signal: [Double], _ truth: [Double], skip: Int) -> Double {
        var sum = 0.0
        for index in skip..<(signal.count - skip) {
            let error: Double = signal[index] - truth[index]
            sum += error * error
        }
        return (sum / Double(signal.count - 2 * skip)).squareRoot()
    }

    func testOneCallFormEqualsRecommendedScaledParametersInTheSameMode() {
        for fps in [30.0, 59.94, 120, 240] {
            let track = ankleTrack(fps: fps, seed: 1)
            for mode in OneEuroFilter.Mode.allCases {
                let parameters = OneEuroFilter.Parameters.recommended(fps: fps, mode: mode).scaled(forSignalUnitsPerLegLength: 420)
                let expected = OneEuroFilter.smooth(track.noisy, timestamps: track.times, parameters: parameters, mode: mode)
                let actual = OneEuroFilter.smooth(track.noisy, timestamps: track.times, fps: fps, signalUnitsPerLegLength: 420, mode: mode)
                XCTAssertEqual(actual, expected, "\(fps) fps, \(mode)")
                XCTAssertEqual(actual.count, track.noisy.count)
            }
            // The default is the offline, zero-phase pass.
            XCTAssertEqual(OneEuroFilter.smooth(track.noisy, timestamps: track.times, fps: fps, signalUnitsPerLegLength: 420),
                           OneEuroFilter.smooth(track.noisy, timestamps: track.times, fps: fps, signalUnitsPerLegLength: 420, mode: .zeroPhase))
        }
    }

    /// The same clip in pixels and in leg lengths must come out identical once the scale is passed.
    func testResultDoesNotDependOnTheUnitOfTheCoordinates() {
        let track = ankleTrack(fps: 120, seed: 2)
        let inPixels = OneEuroFilter.smooth(track.noisy, timestamps: track.times, fps: 120, signalUnitsPerLegLength: 420)
        let inLegLengths = OneEuroFilter.smooth(track.noisy.map { $0 / 420 }, timestamps: track.times, fps: 120, signalUnitsPerLegLength: 1)
        for index in inPixels.indices { XCTAssertEqual(inPixels[index] / 420, inLegLengths[index], accuracy: 1e-10) }
    }

    func testUnusableScaleOrMismatchedTimestampsReturnTheInput() {
        let track = ankleTrack(fps: 120, seed: 3)
        for scale in [0, -420, Double.nan, Double.infinity] {
            XCTAssertEqual(OneEuroFilter.smooth(track.noisy, timestamps: track.times, fps: 120, signalUnitsPerLegLength: scale), track.noisy, "\(scale)")
        }
        XCTAssertEqual(OneEuroFilter.smooth(track.noisy, timestamps: [0, 1], fps: 120, signalUnitsPerLegLength: 420), track.noisy)
        XCTAssertEqual(OneEuroFilter.smooth([], timestamps: [], fps: 120, signalUnitsPerLegLength: 420), [])
    }

    /// What the scaling is for. On pixel coordinates the scaled zero-phase pass removes a large part of the
    /// jitter at every tier; the leg-length tables applied to pixels WITHOUT scaling remove next to none of it
    /// (nothing in the causal mode, at most about 10 % in the zero-phase mode).
    func testScaledPassRemovesJitterWhereTheUnscaledTablesDoAlmostNothing() {
        for (fps, limit) in [(60.0, 0.85), (120.0, 0.7), (240.0, 0.55)] {
            let track = ankleTrack(fps: fps, seed: 4)
            let skip = Int(fps / 2)
            let raw = rmsError(track.noisy, track.clean, skip: skip)
            XCTAssertEqual(raw, 4.2, accuracy: 0.5)
            let smoothed = OneEuroFilter.smooth(track.noisy, timestamps: track.times, fps: fps, signalUnitsPerLegLength: 420)
            XCTAssertLessThan(rmsError(smoothed, track.clean, skip: skip), limit * raw, "\(fps) fps")
            for mode in OneEuroFilter.Mode.allCases {
                let unscaled = OneEuroFilter.smooth(track.noisy, timestamps: track.times, parameters: .recommended(fps: fps, mode: mode), mode: mode)
                let floor = mode == .causal ? 0.97 : 0.85
                XCTAssertGreaterThan(rmsError(unscaled, track.clean, skip: skip), floor * raw, "\(fps) fps, \(mode): pixels passed straight to the tables")
            }
        }
    }
}
