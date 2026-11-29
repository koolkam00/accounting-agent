import Core
import Foundation

/// The "small Savitzky–Golay window" of spec §4.6.1, scaled to the frame rate so it spans about the same time
/// at 60, 120 and 240 fps. Symmetric, so it adds no phase shift.
struct SmoothingWindow: Sendable, Equatable {
    let frames: Int
    let polynomialOrder: Int
    let dt: Double

    init(configuration: GaitConfiguration, dt: Double) {
        let half = max(2, Int((configuration.savitzkyGolayHalfWindowSeconds / dt).rounded()))
        var window = 2 * half + 1
        let order = max(1, configuration.savitzkyGolayPolynomialOrder)
        if window <= order { window = order + 1 + (order % 2) }      // odd and larger than the order
        frames = window
        polynomialOrder = order
        self.dt = dt
    }

    func canFilter(count: Int) -> Bool {
        SignalProcessing.savitzkyGolayIsApplicable(count: count, window: frames, polynomialOrder: polynomialOrder, derivative: 1, sampleSpacing: dt)
    }

    func smoothed(_ values: [Double]) -> [Double] {
        SignalProcessing.savitzkyGolay(values, window: frames, polynomialOrder: polynomialOrder)
    }

    /// First time derivative (units per second).
    func velocity(_ values: [Double]) -> [Double] {
        SignalProcessing.savitzkyGolay(values, window: frames, polynomialOrder: polynomialOrder, derivative: 1, sampleSpacing: dt)
    }
}
