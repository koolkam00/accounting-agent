import XCTest
@testable import Core

/// Review tests for `Interpolation.piecewiseLinear`: the whole seed table of spec §4 worked by hand, and a
/// linear-scan reference on random tables (the implementation uses a binary search).
final class InterpolationIndependentTests: XCTestCase {
    /// Spec §4 "Seed speed-aware bands … linearly interpolated, clamped at the ends".
    private let speeds = [2.5, 3.3, 4.0, 5.0]
    private let cadenceLow = [155.0, 162, 170, 178]
    private let cadenceHigh = [172.0, 180, 188, 196]
    private let contactLow = [260.0, 225, 200, 175]
    private let contactHigh = [310.0, 275, 245, 215]

    private func bands(at speed: Double) -> [Double?] {
        [cadenceLow, cadenceHigh, contactLow, contactHigh].map { Interpolation.piecewiseLinear(at: speed, xs: speeds, ys: $0) }
    }

    func testSeedBandTableByHand() {
        // (speed, cadence low, cadence high, GCT low, GCT high)
        let expected: [(Double, [Double])] = [
            (2.5, [155, 172, 260, 310]),                    // first row
            (3.3, [162, 180, 225, 275]),                    // "If speed is unknown, use the 3.3 m/s row"
            (2.9, [158.5, 176, 242.5, 292.5]),              // halfway between 2.5 and 3.3
            (3.65, [166, 184, 212.5, 260]),                 // halfway between 3.3 and 4.0
            (4.5, [174, 192, 187.5, 230]),                  // halfway between 4.0 and 5.0
            (3.92157, [169.104, 187.104, 202.801, 248.361]),   // Maya's 4:15 /km: 0.88796 of the way from 3.3 to 4.0
            (2.0, [155, 172, 260, 310]),                    // clamped below
            (0, [155, 172, 260, 310]),
            (5.0, [178, 196, 175, 215]),                    // last row
            (7.5, [178, 196, 175, 215]),                    // clamped above: sprinting does not extrapolate the band
        ]
        for (speed, values) in expected {
            let actual = bands(at: speed)
            for column in 0..<4 {
                XCTAssertEqual(actual[column] ?? .nan, values[column], accuracy: 0.001, "speed \(speed), column \(column)")
            }
        }
        // Cadence bands rise and contact-time bands fall with speed, with no jumps at the knots.
        var previous = bands(at: 2.0)
        for step in 1...400 {
            let current = bands(at: 2.0 + Double(step) * 0.01)
            XCTAssertGreaterThanOrEqual(current[0] ?? .nan, previous[0] ?? .nan)
            XCTAssertLessThanOrEqual(current[2] ?? .nan, previous[2] ?? .nan)
            XCTAssertLessThan(abs((current[0] ?? .nan) - (previous[0] ?? .nan)), 0.12, "at most 11.4 spm per m/s")
            XCTAssertLessThan(abs((current[2] ?? .nan) - (previous[2] ?? .nan)), 0.45, "at most 43.75 ms per m/s")
            previous = current
        }
    }

    /// Reference: walk the segments from the left and interpolate in the first one that contains `x`.
    private func byLinearScan(_ x: Double, _ xs: [Double], _ ys: [Double]) -> Double {
        if x < xs[0] { return ys[0] }
        var result = ys[ys.count - 1]
        for index in 1..<xs.count where x < xs[index] {
            let width = xs[index] - xs[index - 1]
            result = ys[index - 1] + (ys[index] - ys[index - 1]) * (x - xs[index - 1]) / width
            break
        }
        return result
    }

    func testMatchesALinearScanOnRandomTablesWithRepeatedKnots() throws {
        var generator = SeededGenerator(seed: 2718)
        for _ in 0..<200 {
            let count = 1 + Int(RandomSampling.uniformIndex(below: 12, using: &generator))
            var xs = [Double]()
            var x = generator.nextGaussian(mean: 0, standardDeviation: 5)
            for _ in 0..<count {
                // One knot in four repeats the previous x (a step in the table).
                if !xs.isEmpty, RandomSampling.uniformIndex(below: 4, using: &generator) != 0 { x += 0.1 + generator.nextUniform() }
                xs.append(x)
            }
            let ys = (0..<count).map { _ in generator.nextGaussian(mean: 100, standardDeviation: 30) }
            var queries = xs + [xs[0] - 1, xs[count - 1] + 1]
            for _ in 0..<10 { queries.append(xs[0] - 0.5 + (xs[count - 1] - xs[0] + 1) * generator.nextUniform()) }
            for query in queries {
                let actual = try XCTUnwrap(Interpolation.piecewiseLinear(at: query, xs: xs, ys: ys))
                XCTAssertEqual(actual, byLinearScan(query, xs, ys), accuracy: 1e-9, "x = \(query) in \(xs)")
                XCTAssertGreaterThanOrEqual(actual, (ys.min() ?? 0) - 1e-9, "never outside the tabulated values")
                XCTAssertLessThanOrEqual(actual, (ys.max() ?? 0) + 1e-9)
            }
        }
    }
}
