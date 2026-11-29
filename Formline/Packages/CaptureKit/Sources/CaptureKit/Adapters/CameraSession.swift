#if os(iOS)
import AVFoundation
import Core
import CoreMedia
import CoreVideo
import Foundation

/// Receives every camera frame, on the capture queue, the moment it arrives. The recorder is one; the live
/// frame source is another. Keep `consume` short: the next frame is 4 ms away at 240 fps.
public protocol CameraSampleBufferConsumer: AnyObject, Sendable {
    func consume(_ sampleBuffer: CMSampleBuffer)
    /// The camera stopped delivering frames (interrupted, or a runtime error).
    func cameraDidStop()
}

public enum CameraSessionError: Error, Equatable, Sendable {
    /// The runner has not allowed camera access.
    case accessDenied
    case noBackCamera
    case cannotAddInput
    case cannotAddOutput
    /// None of the camera's formats is usable (see `FormatSelector`).
    case noUsableFormat
}

/// The back wide camera as a VIDEO-ONLY capture session: one camera input, one video data output, nothing else.
///
/// Thin by design. Which format to use is `FormatSelector`'s decision; which way is up is `CaptureOrientation`'s;
/// this type only carries them out. Frames are delivered upright (the connection rotates them for the capture
/// orientation), as 8-bit 4:2:0 pixel buffers, to every registered `CameraSampleBufferConsumer`.
///
/// Create one for the capture screen, `start()` it for the preview, and `stop()` it when the screen goes away.
public final class CameraSession: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, CameraPreviewLayerProviding, @unchecked Sendable {
    // @unchecked Sendable: the capture session, its output and the camera are only touched on `sessionQueue`
    // (a serial queue); `consumers`, `selection`, `camera` and `observers` are guarded by `lock`.
    private let session = AVCaptureSession()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "app.formline.capture.session")
    private let videoQueue = DispatchQueue(label: "app.formline.capture.video")
    private let formatSelector: FormatSelector
    private let lock = NSLock()
    private var consumers: [ObjectIdentifier: any CameraSampleBufferConsumer] = [:]
    private var selection: FormatSelection?
    private var camera: AVCaptureDevice?
    private var observers: [any NSObjectProtocol] = []

    /// How the phone is propped up; fixes which way is up in the frames.
    public let orientation: CaptureOrientation

    public init(orientation: CaptureOrientation, formatSelector: FormatSelector = FormatSelector()) {
        self.orientation = orientation
        self.formatSelector = formatSelector
        super.init()
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: Permission

    /// True when the runner has already allowed camera access.
    public static var isAuthorized: Bool {
        AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    }

    /// True when the runner has not been asked yet.
    public static var needsToAsk: Bool {
        AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
    }

    /// Asks for camera access (video only) and returns the answer.
    public static func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    // MARK: Lifecycle

    /// Chooses the format and wires the session. Safe to call again: the first result is returned.
    @discardableResult
    public func configure() async throws -> FormatSelection {
        try await onSessionQueue { try self.configureOnQueue() }
    }

    /// Configures if needed and starts the flow of frames.
    public func start() async throws {
        try await onSessionQueue {
            _ = try self.configureOnQueue()
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    public func stop() async {
        try? await onSessionQueue {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    /// The format and frame rate in use; `nil` before `configure()`.
    public var selectedFormat: FormatSelection? {
        withLock { selection }
    }

    /// Upright size of the frames in pixels; `nil` before `configure()`.
    public var uprightFrameSize: PixelSize? {
        guard let format = selectedFormat?.format else { return nil }
        let long = Double(max(format.width, format.height))
        let short = Double(min(format.width, format.height))
        return orientation.isLandscape ? PixelSize(width: long, height: short) : PixelSize(width: short, height: long)
    }

    // MARK: Consumers

    public func addConsumer(_ consumer: any CameraSampleBufferConsumer) {
        withLock { consumers[ObjectIdentifier(consumer)] = consumer }
    }

    public func removeConsumer(_ consumer: any CameraSampleBufferConsumer) {
        withLock { consumers[ObjectIdentifier(consumer)] = nil }
    }

    // MARK: Preview

    @MainActor
    public func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        return layer
    }

    // MARK: AVCaptureVideoDataOutputSampleBufferDelegate (capture queue)

    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        for consumer in currentConsumers() { consumer.consume(sampleBuffer) }
    }

    // MARK: Internals

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    /// The camera, for reading its current exposure. `nil` before `configure()`.
    var configuredCamera: AVCaptureDevice? {
        withLock { camera }
    }

    func onSessionQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async {
                continuation.resume(with: Result { try work() })
            }
        }
    }

    private func currentConsumers() -> [any CameraSampleBufferConsumer] {
        withLock { Array(consumers.values) }
    }

    private func configureOnQueue() throws -> FormatSelection {
        if let selection = selectedFormat { return selection }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { throw CameraSessionError.accessDenied }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraSessionError.noBackCamera
        }
        let formats = device.formats
        guard let selection = formatSelector.select(from: Self.descriptors(for: formats)), formats.indices.contains(selection.format.id) else {
            throw CameraSessionError.noUsableFormat
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraSessionError.cannotAddInput }
        session.addInput(input)

        // Every frame matters for the recording, so late frames are not thrown away.
        videoOutput.alwaysDiscardsLateVideoFrames = false
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(videoOutput) else { throw CameraSessionError.cannotAddOutput }
        session.addOutput(videoOutput)

        // Format and frame rate together, inside the session's configuration block, after the input is attached
        // (setting the format moves the session to its input-priority preset).
        let chosen = formats[selection.format.id]
        let frameDuration = Self.frameDuration(for: selection.frameRate, in: chosen.videoSupportedFrameRateRanges)
        try device.lockForConfiguration()
        device.activeFormat = chosen
        device.activeVideoMinFrameDuration = frameDuration
        device.activeVideoMaxFrameDuration = frameDuration
        device.unlockForConfiguration()

        // Upright frames for the way the phone is propped. Set before the session starts: on a video data
        // output the rotation is applied to the pixels and reconfigures the pipeline.
        if let connection = videoOutput.connection(with: .video) {
            let angle = CGFloat(orientation.backCameraRotationAngle)
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        }

        observeInterruptions()
        withLock {
            self.selection = selection
            camera = device
        }
        return selection
    }

    /// When the system takes the camera away, tell the consumers so that a capture does not wait for ever.
    private func observeInterruptions() {
        let center = NotificationCenter.default
        var tokens: [any NSObjectProtocol] = []
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification] {
            tokens.append(center.addObserver(forName: name, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                for consumer in self.currentConsumers() { consumer.cameraDidStop() }
            })
        }
        withLock { observers.append(contentsOf: tokens) }
    }

    /// The frame duration to lock the camera to. A duration outside the format's ranges is an exception, so a
    /// rate the ranges only nearly reach (239.76 for 240) falls back to the fastest duration the format has.
    static func frameDuration(for frameRate: Double, in ranges: [AVFrameRateRange]) -> CMTime {
        let wanted = frameRate.rounded()
        if wanted >= 1, ranges.contains(where: { $0.minFrameRate <= wanted && wanted <= $0.maxFrameRate }) {
            return CMTime(value: 1, timescale: CMTimeScale(wanted))
        }
        return ranges.max { $0.maxFrameRate < $1.maxFrameRate }?.minFrameDuration ?? CMTime.invalid
    }

    /// One descriptor per camera format, `id` = position in the camera's list.
    static func descriptors(for formats: [AVCaptureDevice.Format]) -> [CaptureFormatDescriptor] {
        var descriptors: [CaptureFormatDescriptor] = []
        for (index, format) in formats.enumerated() {
            let ranges = format.videoSupportedFrameRateRanges
            guard let fastest = ranges.map(\.maxFrameRate).max(), let slowest = ranges.map(\.minFrameRate).min() else { continue }
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let pixelFormat = CMFormatDescriptionGetMediaSubType(format.formatDescription)
            let isTenBit = pixelFormat == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
                || pixelFormat == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
            let fieldOfView = Double(format.videoFieldOfView)
            descriptors.append(CaptureFormatDescriptor(
                id: index, width: Int(dimensions.width), height: Int(dimensions.height), minFrameRate: slowest, maxFrameRate: fastest,
                requiresAudio: false, isBinned: format.isVideoBinned, isHighDynamicRange: isTenBit,
                fieldOfViewDegrees: fieldOfView > 0 ? fieldOfView : nil))
        }
        return descriptors
    }
}
#endif
