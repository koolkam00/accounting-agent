import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

final class SampledCurveTests: XCTestCase {
    private func times(_ count: Int, fps: Double = 100, skipping: Set<Int> = []) -> [TimeInterval] {
        (0..<count).filter { !skipping.contains($0) }.map { Double($0) / fps }
    }

    func testInterpolatesBetweenSamples() {
        let grid = times(11)
        let curve = SampledCurve(times: grid, samples: grid.map { 10 * $0 }, nominalFPS: 100)
        XCTAssertEqual(curve.interval, 0.01, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(curve.value(at: 0.05)), 0.5, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(curve.value(at: 0.0537)), 0.537, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(curve.value(at: 0)), 0, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(curve.value(at: 0.1)), 1, accuracy: 1e-12)
        // Up to half a sample outside the curve is pulled to its end; further out there is no value.
        XCTAssertEqual(try XCTUnwrap(curve.value(at: 0.104)), 1, accuracy: 1e-12)
        XCTAssertNil(curve.value(at: 0.2))
        XCTAssertNil(curve.value(at: -0.1))
        XCTAssertNil(curve.value(at: .nan))
    }

    func testShortGapsAreBridgedAndLongGapsAreNot() {
        // Frames 4 and 5 dropped (30 ms between their neighbours): bridged, and good enough to read an instant from.
        // Frames 10…12 dropped (40 ms): bridged for a maximum or a mean, too long to read an instant from.
        // Frames 20…39 dropped (210 ms): a hole.
        let skipped = Set([4, 5, 10, 11, 12]).union(20..<40)
        let grid = times(60, skipping: skipped)
        let curve = SampledCurve(times: grid, samples: grid.map { 100 * $0 }, nominalFPS: 100)
        XCTAssertEqual(curve.values.count, 60, "the grid keeps the place of dropped frames")
        XCTAssertEqual(try XCTUnwrap(curve.value(at: 0.045)), 4.5, accuracy: 1e-9, "bridged linearly")
        XCTAssertEqual(try XCTUnwrap(curve.value(at: 0.04)), 4, accuracy: 1e-9, "exactly on a dropped frame")
        XCTAssertEqual(curve.measured[4], false)
        XCTAssertEqual(curve.measured[3], true)
        XCTAssertEqual(curve.bridgedSpan[4], 0.03, accuracy: 1e-9)
        XCTAssertNil(curve.value(at: 0.11), "no instant is read from the middle of a 40 ms gap")
        XCTAssertNil(curve.value(at: 0.095), "… nor from its edge")
        XCTAssertEqual(try XCTUnwrap(curve.maximum(from: 0.07, to: 0.15)), 15, accuracy: 1e-9, "but a range may cross it")
        XCTAssertEqual(try XCTUnwrap(curve.mean(from: 0.07, to: 0.15)), 11, accuracy: 1e-9)
        XCTAssertNil(curve.value(at: 0.3), "nothing is invented inside a long gap")
        XCTAssertNil(curve.maximum(from: 0.1, to: 0.5), "a range that crosses a long gap has no extreme")
        XCTAssertNotNil(curve.maximum(from: 0.41, to: 0.5))
    }

    func testMissingSamplesAndIrregularInput() {
        let grid = times(10)
        var samples: [Double?] = grid.map { $0 }
        samples[3] = nil
        samples[7] = .nan
        let curve = SampledCurve(times: grid, samples: samples, nominalFPS: 100)
        XCTAssertNotNil(curve.value(at: 0.03), "a single missing sample is bridged")
        XCTAssertEqual(curve.measured[7], false, "a non-finite sample counts as missing")
        XCTAssertTrue(SampledCurve(times: [], samples: [], nominalFPS: 100).isEmpty)
        XCTAssertTrue(SampledCurve(times: [0, 1], samples: [1], nominalFPS: 100).isEmpty, "mismatched input gives an empty curve")
        let single = SampledCurve(times: [2.0], samples: [5.0], nominalFPS: 100)
        XCTAssertEqual(single.value(at: 2.0), 5)
    }

    func testMaximumMinimumAndMeanUseTheExactEndPoints() {
        // A triangle wave peaking at t = 0.055, between two samples.
        let grid = times(12)
        let curve = SampledCurve(times: grid, samples: grid.map { 1 - abs($0 - 0.05) * 10 }, nominalFPS: 100)
        XCTAssertEqual(try XCTUnwrap(curve.maximum(from: 0.0, to: 0.11)), 1, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(curve.minimum(from: 0.0, to: 0.11)), 0.4, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(curve.maximum(from: 0.012, to: 0.028)), 0.78, accuracy: 1e-12, "the end point itself is the maximum")
        // Mean of a straight line is its midpoint, whatever the end points.
        let line = SampledCurve(times: grid, samples: grid.map { 3 + 20 * $0 }, nominalFPS: 100)
        XCTAssertEqual(try XCTUnwrap(line.mean(from: 0.013, to: 0.087)), 3 + 20 * 0.05, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(line.mean(from: 0.04, to: 0.04)), 3.8, accuracy: 1e-12)
        XCTAssertNil(line.mean(from: 0.08, to: 0.02))
    }

    func testLowPassRemovesFastNoiseAndKeepsSlowMotion() {
        let fps = 240.0
        let grid = (0..<480).map { Double($0) / fps }
        let slow = grid.map { 10 * sin(2 * Double.pi * 1.5 * $0) }
        let noisy = zip(grid, slow).map { $1 + 2 * sin(2 * Double.pi * 40 * $0) }
        let curve = SampledCurve(times: grid, samples: noisy, nominalFPS: fps)
            .lowPassed(designCutoffHz: AngleFilter.designCutoffHz(for: .fps240), order: AngleFilter.order)
        var worst = 0.0
        for index in 30..<450 { worst = max(worst, abs((curve.values[index] ?? .nan) - slow[index])) }
        XCTAssertLessThan(worst, 0.4, "40 Hz ripple of ±2 is removed; the 1.5 Hz motion passes almost untouched")
        // The cutoff convention: −3 dB at 8 Hz after both passes (contract B6).
        XCTAssertEqual(AngleFilter.cutoffHz(for: .fps240), 8)
        XCTAssertEqual(AngleFilter.cutoffHz(for: .fps120), 8)
        XCTAssertEqual(AngleFilter.designCutoffHz(for: .fps120), 8 / 0.802, accuracy: 1e-12)
        let tone = grid.map { sin(2 * Double.pi * 8 * $0) }
        let filtered = SampledCurve(times: grid, samples: tone, nominalFPS: fps)
            .lowPassed(designCutoffHz: AngleFilter.designCutoffHz(for: .fps240), order: AngleFilter.order)
        let amplitude = (150..<330).map { abs(filtered.values[$0] ?? 0) }.max() ?? 0
        XCTAssertEqual(amplitude, 0.707, accuracy: 0.02, "an 8 Hz tone comes out 3 dB down")
    }

    /// The event window: a quadratic Savitzky–Golay fit leaves a parabola untouched (no bias at a curved corner)
    /// and averages noise.
    func testEventWindowKeepsCurvatureAndRemovesNoise() {
        let fps = 240.0
        let grid = (0..<120).map { Double($0) / fps }
        let parabola = grid.map { 5 + 300 * ($0 - 0.25) * ($0 - 0.25) }
        let smooth = SampledCurve(times: grid, samples: parabola, nominalFPS: fps).savitzkyGolaySmoothed(window: 9, polynomialOrder: 2)
        for index in grid.indices { XCTAssertEqual(smooth.values[index] ?? .nan, parabola[index], accuracy: 1e-9) }
        // A sharp corner (the knee turning from extending to flexing at 300°/s): the 8 Hz low-pass lifts it by
        // several degrees, the event window by a fraction of that.
        let corner = grid.map { 6 + 300 * abs($0 - 0.25) }
        let cornerCurve = SampledCurve(times: grid, samples: corner, nominalFPS: fps)
        let lowPassLift = (cornerCurve.lowPassed(designCutoffHz: AngleFilter.designCutoffHz(for: .fps240), order: AngleFilter.order).values[60] ?? 0) - 6
        let windowLift = (cornerCurve.savitzkyGolaySmoothed(window: 9, polynomialOrder: 2).values[60] ?? 0) - 6
        XCTAssertGreaterThan(lowPassLift, 3)
        XCTAssertLessThan(windowLift, 1.2)
        XCTAssertGreaterThan(windowLift, 0)
        // Alternating ±1 noise on a constant is cut to a fraction.
        let noisy = grid.indices.map { 10 + ($0 % 2 == 0 ? 1.0 : -1.0) }
        let calmed = SampledCurve(times: grid, samples: noisy, nominalFPS: fps).savitzkyGolaySmoothed(window: 9, polynomialOrder: 2)
        XCTAssertLessThan(abs((calmed.values[60] ?? 0) - 10), 0.35)
        XCTAssertEqual(EventWindow.samples(for: .fps240), 9)
        XCTAssertEqual(EventWindow.samples(for: .fps120), 5)
        XCTAssertNil(EventWindow.samples(for: .fps60))
        // An unusable window changes nothing.
        XCTAssertEqual(SampledCurve(times: grid, samples: noisy, nominalFPS: fps).savitzkyGolaySmoothed(window: 4, polynomialOrder: 2).values, noisy)
    }

    func testDetrend() {
        let grid = times(50)
        let curve = SampledCurve(times: grid, samples: grid.map { 7 + 30 * $0 }, nominalFPS: 100).detrended(slopePerSecond: 30)
        XCTAssertEqual(try XCTUnwrap(curve.minimum(from: 0, to: 0.49)), 7, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(curve.maximum(from: 0, to: 0.49)), 7, accuracy: 1e-9)
    }
}
