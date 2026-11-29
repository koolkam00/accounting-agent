import Core

/// How the last clip was filmed, so the re-film reminder can say exactly what to repeat.
public struct RefilmConditions: Codable, Sendable, Equatable {
    /// Side or rear view.
    public var view: CameraView
    /// Treadmill or outdoors.
    public var environment: CaptureEnvironment
    /// Side view: the body side that faced the camera, when every pass agreed.
    public var nearSide: BodySide?
    /// Side view: true when the runner passed the camera in both directions (an out-and-back clip), so both
    /// sides were filmed and no single side can be named.
    public var filmedBothDirections: Bool

    /// - Parameters:
    ///   - nearSide: Ignored by the reminder when `filmedBothDirections` is true.
    public init(view: CameraView, environment: CaptureEnvironment, nearSide: BodySide? = nil, filmedBothDirections: Bool = false) {
        self.view = view
        self.environment = environment
        self.nearSide = nearSide
        self.filmedBothDirections = filmedBothDirections
    }

    /// The conditions of a finished analysis. The near side comes from the passes GaitKit found; the capture
    /// fingerprint is used only when no pass names a side. Passes that disagree mean both sides were filmed.
    public init(_ analysis: SessionAnalysis) {
        let sides = Set(analysis.gait.passes.compactMap(\.nearSide))
        let bothDirections = analysis.capture.view == .side && sides.count > 1
        let nearSide: BodySide? = bothDirections ? nil : (sides.first ?? analysis.capture.fingerprint.nearSide)
        self.init(view: analysis.capture.view, environment: analysis.capture.environment,
                  nearSide: analysis.capture.view == .side ? nearSide : nil, filmedBothDirections: bothDirections)
    }
}
