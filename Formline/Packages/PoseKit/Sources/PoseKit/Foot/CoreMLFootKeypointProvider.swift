#if os(iOS)
import Core
import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import ImageIO
import Vision

/// Heel and toe keypoints from a bundled FootPose Core ML model, when there is one.
///
/// **Core ML runs on this device.** The model is loaded from a file URL and evaluated in-process; this type opens
/// no network connection and uploads nothing.
///
/// The MVP ships no model, so `isAvailable` is normally `false` and the [F] metrics take their ankle fallback.
/// The provider becomes available only when a compiled model exists at the URL AND its inputs and outputs match
/// `FootPoseModelInterface` (the documented interface, version 1). A model that does not match is ignored rather
/// than guessed at.
///
/// It is a thin adapter: where to crop, how to check the interface and how to read the output are decided in
/// `FootPoseCrop` and `FootPoseModelInterface`, which are unit-tested without Core ML. Vision does the cropping,
/// rotating and scaling of the pixel buffer into the model's image input (`VNCoreMLRequest`).
public struct CoreMLFootKeypointProvider: FootKeypointProvider {
    /// Resource name of the compiled model: `FootPose.mlmodelc`.
    public static let bundledModelName = "FootPose"

    /// Where the compiled model would be in a bundle; `nil` when none is bundled (the MVP).
    public static func bundledModelURL(in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: bundledModelName, withExtension: "mlmodelc")
    }

    private let runner: FootPoseModelRunner?
    private let identifier: String?
    /// Orientation assumed for a buffer whose shape is the frame's upright shape turned on its side.
    public let rotatedBufferOrientation: PoseBufferOrientation

    /// - Parameter modelURL: a compiled model (`.mlmodelc`), or `nil` when none is bundled.
    public init(modelURL: URL?, rotatedBufferOrientation: PoseBufferOrientation = .right) {
        self.rotatedBufferOrientation = rotatedBufferOrientation
        guard let modelURL,
              let model = try? MLModel(contentsOf: modelURL, configuration: MLModelConfiguration()),
              FootPoseModelInterface.conforms(Self.signature(of: model.modelDescription)),
              let visionModel = try? VNCoreMLModel(for: model) else {
            runner = nil
            identifier = nil
            return
        }
        runner = FootPoseModelRunner(visionModel)
        identifier = FootPoseModelInterface.modelIdentifier(
            versionString: model.modelDescription.metadata[MLModelMetadataKey.versionString] as? String)
    }

    public var isAvailable: Bool { runner != nil }
    public var modelIdentifier: String? { identifier }

    public func footKeypoints(in frame: VideoFrame, body: PoseFrame) async throws -> [JointName: Keypoint] {
        guard let runner, case .image(let image) = frame.payload, let buffer = image.pixelBuffer else { return [:] }
        let bufferSize = PixelSize(width: Double(CVPixelBufferGetWidth(buffer)), height: Double(CVPixelBufferGetHeight(buffer)))
        let orientation = PoseBufferOrientation.resolve(bufferSize: bufferSize, uprightSize: frame.size,
                                                        whenRotated: rotatedBufferOrientation)
        var joints: [JointName: Keypoint] = [:]
        for side in BodySide.allCases {
            guard let crop = FootPoseCrop.region(for: body, side: side, imageSize: frame.size) else { continue }
            let region = crop.visionRegionOfInterest(in: frame.size)
            let values = try runner.keypointValues(
                in: buffer, orientation: orientation.imagePropertyOrientation,
                regionOfInterest: CGRect(x: region.x, y: region.y, width: region.width, height: region.height))
            for (joint, keypoint) in FootPoseModelInterface.keypoints(from: values, side: side, crop: crop) {
                joints[joint] = keypoint
            }
        }
        return joints
    }

    // MARK: Model description → signature

    private static func signature(of description: MLModelDescription) -> FootPoseModelSignature {
        FootPoseModelSignature(inputs: features(description.inputDescriptionsByName),
                               outputs: features(description.outputDescriptionsByName))
    }

    private static func features(_ descriptions: [String: MLFeatureDescription]) -> [FootPoseModelSignature.Feature] {
        descriptions.keys.sorted().compactMap { name in
            guard let description = descriptions[name] else { return nil }
            switch description.type {
            case .image:
                let constraint = description.imageConstraint
                return FootPoseModelSignature.Feature(
                    name: name, kind: .image(width: constraint?.pixelsWide ?? 0, height: constraint?.pixelsHigh ?? 0))
            case .multiArray:
                let shape: [Int] = (description.multiArrayConstraint?.shape ?? []).map { $0.intValue }
                return FootPoseModelSignature.Feature(name: name, kind: .multiArray(shape: shape))
            default:
                return FootPoseModelSignature.Feature(name: name, kind: .other)
            }
        }
    }
}

/// Owns the loaded model. Core ML asks for a model instance to be used from one thread at a time, so every
/// prediction runs inside `lock`; that lock is what makes this class safe to share (`@unchecked Sendable`).
private final class FootPoseModelRunner: @unchecked Sendable {
    private let lock = NSLock()
    private let model: VNCoreMLModel

    init(_ model: VNCoreMLModel) {
        self.model = model
    }

    /// Runs the model on one region of the frame and returns the "keypoints" output row by row
    /// (empty when the output is missing or not the documented shape).
    func keypointValues(in buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation, regionOfInterest: CGRect) throws -> [Double] {
        try lock.withLock {
            let request = VNCoreMLRequest(model: model)
            request.imageCropAndScaleOption = .scaleFill
            request.regionOfInterest = regionOfInterest
            let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation, options: [:])
            try handler.perform([request])

            let observations = (request.results ?? []).compactMap { $0 as? VNCoreMLFeatureValueObservation }
            guard let output = observations.first(where: { $0.featureName == FootPoseModelInterface.keypointsOutputName }),
                  let array = output.featureValue.multiArrayValue else { return [] }
            let shape: [Int] = array.shape.map { $0.intValue }
            guard FootPoseModelInterface.isKeypointsShape(shape) else { return [] }
            let leading = [NSNumber](repeating: NSNumber(value: 0), count: shape.count - 2)
            var values: [Double] = []
            for row in 0..<FootPoseModelInterface.keypointOrder.count {
                for column in 0..<FootPoseModelInterface.valuesPerKeypoint {
                    let key: [NSNumber] = leading + [NSNumber(value: row), NSNumber(value: column)]
                    values.append(array[key].doubleValue)
                }
            }
            return values
        }
    }
}
#endif
