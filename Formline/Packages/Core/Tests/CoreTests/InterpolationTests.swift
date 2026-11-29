import XCTest
@testable import Core

final class InterpolationTests: XCTestCase {
    /// Spec §4 seed table: speed (m/s) → lower edge of the cadence band (spm).
    private let speeds = [2.5, 3.3, 4.0, 5.0]
    private let cadenceLower = [155.0, 162, 170, 178]
    private let tolerance = 1e-12

    func testReturnsKnotValuesAtKnots() {
        for (speed, cadence) in zip(speeds, cadenceLower) {
            XCTAssertEqual(Interpolation.piecewiseLinear(at: speed, xs: speeds, ys: cadenceLower), cadence)
        }
    }

    func testInterpolatesLinearlyBetweenKnots() throws {
        // Halfway between 2.5 and 3.3: (155 + 162) / 2.
        XCTAssertEqual(try XCTUnwrap(Interpolation.piecewiseLinear(at: 2.9, xs: speeds, ys: cadenceLower)), 158.5, accuracy: tolerance)
        // 3.65 is halfway between 3.3 and 4.0.
        XCTAssertEqual(try XCTUnwrap(Interpolation.piecewiseLinear(at: 3.65, xs: speeds, ys: cadenceLower)), 166, accuracy: 1e-9)
        // A quarter of the way from 4.0 to 5.0.
        XCTAssertEqual(try XCTUnwrap(Interpolation.piecewiseLinear(at: 4.25, xs: speeds, ys: cadenceLower)), 172, accuracy: tolerance)
    }

    /// "linearly interpolated, clamped at the ends": never extrapolate beyond the table.
    func testClampsAtAndBeyondBothEnds() {
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 2.5, xs: speeds, ys: cadenceLower), 155)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 2.4999, xs: speeds, ys: cadenceLower), 155)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 0, xs: speeds, ys: cadenceLower), 155)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: -10, xs: speeds, ys: cadenceLower), 155)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 5.0, xs: speeds, ys: cadenceLower), 178)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 5.0001, xs: speeds, ys: cadenceLower), 178)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 12, xs: speeds, ys: cadenceLower), 178)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 1e300, xs: speeds, ys: cadenceLower), 178)
    }

    func testIsContinuousAndMonotoneForMonotoneKnots() throws {
        var previous = -Double.infinity
        for step in 0...400 {
            let speed = 2.0 + Double(step) * 0.01
            let value = try XCTUnwrap(Interpolation.piecewiseLinear(at: speed, xs: speeds, ys: cadenceLower))
            XCTAssertGreaterThanOrEqual(value, previous)
            XCTAssertLessThan(value - max(previous, 155), 0.2, "no jump larger than the steepest slope allows")
            XCTAssertTrue((155...178).contains(value))
            previous = value
        }
    }

    func testDecreasingValuesInterpolateToo() throws {
        // GCT upper edge falls with speed: 310, 275, 245, 215 ms.
        let upper = [310.0, 275, 245, 215]
        XCTAssertEqual(try XCTUnwrap(Interpolation.piecewiseLinear(at: 4.5, xs: speeds, ys: upper)), 230, accuracy: tolerance)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 9, xs: speeds, ys: upper), 215)
    }

    func testSingleKnotIsConstant() {
        XCTAssertEqual(Interpolation.piecewiseLinear(at: -1, xs: [3], ys: [7]), 7)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 3, xs: [3], ys: [7]), 7)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 100, xs: [3], ys: [7]), 7)
    }

    func testRepeatedKnotMakesAStepAndUsesTheLastRepeat() throws {
        let xs = [0.0, 1, 1, 2]
        let ys = [0.0, 10, 20, 30]
        XCTAssertEqual(try XCTUnwrap(Interpolation.piecewiseLinear(at: 0.5, xs: xs, ys: ys)), 5, accuracy: tolerance)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 1, xs: xs, ys: ys), 20)
        XCTAssertEqual(try XCTUnwrap(Interpolation.piecewiseLinear(at: 1.5, xs: xs, ys: ys)), 25, accuracy: tolerance)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 0, xs: [0, 0, 1], ys: [4, 6, 8]), 6)
        XCTAssertEqual(Interpolation.piecewiseLinear(at: 1, xs: [0, 1, 1], ys: [4, 6, 8]), 8)
    }

    func testInvalidInputGivesNil() {
        XCTAssertNil(Interpolation.piecewiseLinear(at: 1, xs: [], ys: []))
        XCTAssertNil(Interpolation.piecewiseLinear(at: 1, xs: [1, 2], ys: [1]))
        XCTAssertNil(Interpolation.piecewiseLinear(at: 1, xs: [2, 1], ys: [1, 2]), "knots must ascend")
        XCTAssertNil(Interpolation.piecewiseLinear(at: .nan, xs: speeds, ys: cadenceLower))
        XCTAssertNil(Interpolation.piecewiseLinear(at: .infinity, xs: speeds, ys: cadenceLower))
        XCTAssertNil(Interpolation.piecewiseLinear(at: 3, xs: [1, .nan], ys: [1, 2]))
        XCTAssertNil(Interpolation.piecewiseLinear(at: 3, xs: [1, 2], ys: [1, .infinity]))
    }
}
