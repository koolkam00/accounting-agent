import Core

/// The interface a FootPose model must have to be used by `CoreMLFootKeypointProvider`. The MVP ships WITHOUT a
/// model; whoever trains one builds it to this description (version 1), and a model that does not match is
/// treated as absent — the [F] metrics then take their ankle fallback instead of trusting unknown outputs.
///
/// ```
/// File     a COMPILED Core ML model named FootPose.mlmodelc in the app bundle.
///
/// Input    exactly one input, named "image": an image feature of a fixed size chosen by the model
///          (for example 192 × 192). It receives an upright, unmirrored crop of the video frame around ONE
///          foot — a square centred on that foot's ankle, 2 shank lengths (knee→ankle) on a side, moved back
///          inside the picture where it would stick out — stretched to the input size.
///
/// Output   "keypoints": a multi-array of 9 numbers, shape [3, 3] (leading dimensions of 1 are allowed, so
///          [1, 3, 3] works too). One row per keypoint, in the order heel, big toe, small toe; the columns are
///          x, y, confidence. x and y are normalised to the crop: 0…1, origin at the crop's TOP-left, +y down.
///          Confidence is 0…1; a keypoint with confidence 0 is taken as not found. Other outputs are ignored.
///
/// Sides    the model runs once per foot and is never told which foot it is looking at.
///
/// Version  the model's version string (Core ML metadata) becomes the identifier "footpose-<version>",
///          "footpose-1" when it has none.
/// ```
public enum FootPoseModelInterface {
    public static let version = 1
    public static let imageInputName = "image"
    public static let keypointsOutputName = "keypoints"
    /// Row order of the output.
    public static let keypointOrder: [FootKeypointKind] = [.heel, .bigToe, .smallToe]
    /// Columns of the output: x, y, confidence.
    public static let valuesPerKeypoint = 3

    public enum FootKeypointKind: String, Sendable, Equatable, CaseIterable {
        case heel
        case bigToe
        case smallToe

        public func joint(_ side: BodySide) -> JointName {
            switch self {
            case .heel: .heel(side)
            case .bigToe: .bigToe(side)
            case .smallToe: .smallToe(side)
            }
        }
    }

    /// One way a model can fail to match.
    public enum Mismatch: Sendable, Equatable {
        case missingImageInput
        /// The "image" input is not an image, or declares no size.
        case imageInputNotAnImage
        /// Inputs other than "image": nothing could be supplied for them.
        case unexpectedInputs([String])
        case missingKeypointsOutput
        /// The "keypoints" output is not a multi-array of shape [3, 3] (after leading 1s).
        case keypointsShape([Int])
    }

    /// Everything about `signature` that departs from the interface. Empty means the model can be used.
    public static func mismatches(in signature: FootPoseModelSignature) -> [Mismatch] {
        var found: [Mismatch] = []
        if let image = signature.inputs.first(where: { $0.name == imageInputName }) {
            var hasSize = false
            if case .image(let width, let height) = image.kind { hasSize = width > 0 && height > 0 }
            if !hasSize { found.append(.imageInputNotAnImage) }
        } else {
            found.append(.missingImageInput)
        }
        let extra = signature.inputs.map(\.name).filter { $0 != imageInputName }.sorted()
        if !extra.isEmpty { found.append(.unexpectedInputs(extra)) }

        if let keypoints = signature.outputs.first(where: { $0.name == keypointsOutputName }) {
            if case .multiArray(let shape) = keypoints.kind {
                if !isKeypointsShape(shape) { found.append(.keypointsShape(shape)) }
            } else {
                found.append(.keypointsShape([]))
            }
        } else {
            found.append(.missingKeypointsOutput)
        }
        return found
    }

    public static func conforms(_ signature: FootPoseModelSignature) -> Bool {
        mismatches(in: signature).isEmpty
    }

    /// `true` for [3, 3] and for the same with any number of leading 1s.
    public static func isKeypointsShape(_ shape: [Int]) -> Bool {
        guard shape.count >= 2 else { return false }
        let leading = shape.dropLast(2)
        return leading.allSatisfy { $0 == 1 } && Array(shape.suffix(2)) == [keypointOrder.count, valuesPerKeypoint]
    }

    /// "footpose-<version>"; the interface version when the model carries no usable version string.
    public static func modelIdentifier(versionString: String?) -> String {
        let allowed = versionString.map { $0.filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" } } ?? ""
        return "footpose-" + (allowed.isEmpty ? String(version) : allowed)
    }

    /// Decodes the "keypoints" output for one foot: 9 numbers, row by row. Keypoints with a non-finite value or a
    /// confidence of 0 or less are left out; confidence is clamped to 1. Any other count decodes to nothing.
    public static func keypoints(from values: [Double], side: BodySide, crop: FootPoseCrop) -> [JointName: Keypoint] {
        guard values.count == keypointOrder.count * valuesPerKeypoint else { return [:] }
        var joints: [JointName: Keypoint] = [:]
        for (row, kind) in keypointOrder.enumerated() {
            let x = values[row * valuesPerKeypoint]
            let y = values[row * valuesPerKeypoint + 1]
            let confidence = values[row * valuesPerKeypoint + 2]
            guard x.isFinite, y.isFinite, confidence.isFinite, confidence > 0 else { continue }
            let position = crop.pixel(normalizedX: x, normalizedY: y)
            joints[kind.joint(side)] = Keypoint(x: position.x, y: position.y, confidence: min(1, confidence))
        }
        return joints
    }
}

/// What a Core ML model declares about its inputs and outputs, reduced to what the interface check needs.
/// The iOS adapter fills it in from the model's description; tests fill it in by hand.
public struct FootPoseModelSignature: Sendable, Equatable {
    public enum FeatureKind: Sendable, Equatable {
        case image(width: Int, height: Int)
        case multiArray(shape: [Int])
        case other
    }

    public struct Feature: Sendable, Equatable {
        public var name: String
        public var kind: FeatureKind

        public init(name: String, kind: FeatureKind) {
            self.name = name
            self.kind = kind
        }
    }

    public var inputs: [Feature]
    public var outputs: [Feature]

    public init(inputs: [Feature], outputs: [Feature]) {
        self.inputs = inputs
        self.outputs = outputs
    }
}
