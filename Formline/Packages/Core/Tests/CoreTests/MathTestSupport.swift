import XCTest
@testable import Core

/// Shared fixtures and assertions for the numerical tests.
enum MathTestSupport {
    /// 48 samples used as input for the scipy reference filters (generated once with NumPy and rounded to 4 decimals):
    ///     i = np.arange(48)
    ///     np.round(np.sin(0.21*i) + 0.4*np.cos(0.9*i + 0.5) + 0.02*i + rng.normal(0, 0.05, 48), 4)
    static let filterInput: [Double] = [
        0.3518, 0.3826, 0.115, 0.2885, 0.6274, 1.038, 1.4531, 1.4621, 1.2138, 0.8748, 0.739, 0.6875, 1.0332, 1.0171, 0.8323, 0.2604,
        -0.2153, -0.4153, -0.4774, -0.229, -0.0091, -0.1679, -0.5494, -0.8148, -0.8957, -0.5442, -0.0412, 0.3498, 0.5407, 0.3363,
        0.2531, 0.397, 0.8233, 1.4954, 1.8311, 1.8457, 1.6845, 1.393, 1.2454, 1.5783, 1.7926, 1.9062, 1.708, 1.2493, 0.7782, 0.4888,
        0.4528, 0.6382,
    ]

    static func assertEqual(_ actual: [Double], _ expected: [Double], accuracy: Double, _ message: String = "",
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, "count \(message)", file: file, line: line)
        for (index, pair) in zip(actual, expected).enumerated() {
            XCTAssertEqual(pair.0, pair.1, accuracy: accuracy, "index \(index) \(message)", file: file, line: line)
        }
    }

    /// Amplitude and phase (degrees) of the component at `frequency`, by projection onto sine and cosine.
    /// `range` must span a whole number of cycles.
    static func sinusoidFit(_ signal: [Double], frequency: Double, sampleRate: Double, range: Range<Int>) -> (amplitude: Double, phaseDegrees: Double) {
        var sine = 0.0
        var cosine = 0.0
        for index in range {
            let angle = 2 * Double.pi * frequency * Double(index) / sampleRate
            sine += signal[index] * sin(angle)
            cosine += signal[index] * cos(angle)
        }
        let scale = 2 / Double(range.count)
        return ((sine * sine + cosine * cosine).squareRoot() * scale, Angles.degrees(fromRadians: atan2(cosine, sine)))
    }
}
