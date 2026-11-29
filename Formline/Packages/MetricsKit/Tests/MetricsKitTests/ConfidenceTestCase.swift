import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// Shared fixtures for the confidence suites: the real catalog and "ideal" conditions and evidence to vary.
class ConfidenceTestCase: XCTestCase {
    var model: ConfidenceModel!

    override func setUpWithError() throws {
        model = ConfidenceModel(bands: try Fixtures.catalog())
    }

    /// Ideal conditions: side view, treadmill, 240 fps, perfect capture, FootPose available.
    func conditions(view: CameraView = .side, environment: CaptureEnvironment = .treadmill, fps: FPSTier = .fps240,
                            quality: CaptureQuality = CaptureQuality(perpendicularity: 1, frameRate: 1, runnerSize: 1, steadiness: 1),
                            imported: Bool = false, gravity: Bool = true, foot: Bool = true, scaleUncertain: Bool = false,
                            bothDirections: Bool = false, speed: Double? = 3.3) -> MeasurementConditions {
        MeasurementConditions(view: view, environment: environment, fpsTier: fps, captureQuality: quality, isImported: imported,
                              hasMeasuredGravity: gravity, footModelAvailable: foot, scaleIsUncertain: scaleUncertain,
                              hasBothDirections: bothDirections, speedMetersPerSecond: speed)
    }

    /// Strong evidence: confident keypoints, plenty of identical steps.
    func evidence(keypoints: Double = 0.95, steps: Int = 12, values: [Double]? = nil, hip: Double? = nil, shoulder: Double? = nil,
                          usesScale: Bool = true, standing: Bool = true) -> MetricEvidence {
        MetricEvidence(keypointConfidence: keypoints, validSteps: steps, stepValues: values ?? [Double](repeating: 10, count: steps),
                       hipConfidence: hip, shoulderConfidence: shoulder, usesScale: usesScale, hasStandingReference: standing)
    }
}
