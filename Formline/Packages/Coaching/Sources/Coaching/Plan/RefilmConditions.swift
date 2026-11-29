import Core

/// How the last clip was filmed, so the re-film reminder can say exactly what to repeat.
public struct RefilmConditions: Codable, Sendable, Equatable {
    public var view: CameraView
    public var environment: CaptureEnvironment
    /// Side view: the body side that faced the camera, when every pass agreed.
    public var nearSide: BodySide?

    public init(view: CameraView, environment: CaptureEnvironment, nearSide: BodySide? = nil) {
        self.view = view
        self.environment = environment
        self.nearSide = nearSide
    }

    public init(_ analysis: SessionAnalysis) {
        self.init(view: analysis.capture.view, environment: analysis.capture.environment,
                  nearSide: analysis.gait.nearSide ?? analysis.capture.fingerprint.nearSide)
    }
}
