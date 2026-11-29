#if os(iOS)
import AVFoundation
import Core
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ImageIO

/// A recorded movie as a `FrameSource`: every video frame, in order, upright, with its time from clip start.
///
/// Works for clips filmed in Formline (already upright) and for clips imported from the photo library, which
/// store sensor-oriented frames plus a display transform: those frames are turned upright here, one by one, so
/// frame count and timestamps stay exactly those of the file. Frames are decoded one at a time as the consumer
/// asks for them, so a slow consumer never piles up decoded frames in memory. Sound tracks are never opened.
public struct MovieFrameSource: FrameSource {
    public enum SourceError: Error, Equatable, Sendable {
        case noVideoTrack
        /// The file could not be opened or decoded; the text is for logs.
        case cannotRead(String)
        /// A frame could not be turned upright.
        case cannotRotate
    }

    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func describe() async throws -> FrameSourceDescription {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw SourceError.noVideoTrack }
        let duration = try await asset.load(.duration)
        let (naturalSize, transform, frameRate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let stored = PixelSize(width: Double(abs(naturalSize.width)), height: Double(abs(naturalSize.height)))
        let orientation = MovieOrientation(a: Double(transform.a), b: Double(transform.b), c: Double(transform.c), d: Double(transform.d))
        let seconds = CMTimeGetSeconds(duration)
        return FrameSourceDescription(nominalFPS: Double(frameRate), size: orientation.uprightSize(forStored: stored),
                                      durationSeconds: seconds.isFinite ? seconds : nil, isLive: false)
    }

    public func frames() -> AsyncThrowingStream<VideoFrame, any Error> {
        let reader = MovieFrameReader(url: url)
        return AsyncThrowingStream(unfolding: {
            try await reader.nextFrame()
        })
    }
}

/// Decodes one movie, one frame per call.
final class MovieFrameReader: @unchecked Sendable {
    // @unchecked Sendable: `state` is guarded by `lock`. The stream calls `nextFrame()` one call at a time.
    private let url: URL
    private let lock = NSLock()
    private var state: State?
    private let renderer = CIContext(options: [.cacheIntermediates: false])

    private struct State {
        var reader: AVAssetReader
        var output: AVAssetReaderTrackOutput
        var orientation: MovieOrientation
        var firstTimestamp: CMTime?
        var frameIndex = 0
    }

    init(url: URL) {
        self.url = url
    }

    deinit {
        state?.reader.cancelReading()
    }

    func nextFrame() async throws -> VideoFrame? {
        if !isOpen() {
            try await open()
        }
        return try decodeNext()
    }

    private func open() async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw MovieFrameSource.SourceError.noVideoTrack }
        let transform = try await track.load(.preferredTransform)
        let orientation = MovieOrientation(a: Double(transform.a), b: Double(transform.b), c: Double(transform.c), d: Double(transform.d))
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw MovieFrameSource.SourceError.cannotRead(String(describing: error))
        }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw MovieFrameSource.SourceError.cannotRead("the reader rejected the video track") }
        reader.add(output)
        guard reader.startReading() else {
            throw MovieFrameSource.SourceError.cannotRead(reader.error.map { String(describing: $0) } ?? "reading could not start")
        }
        store(State(reader: reader, output: output, orientation: orientation))
    }

    private func isOpen() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return state != nil
    }

    private func store(_ newState: State) {
        lock.lock()
        defer { lock.unlock() }
        state = newState
    }

    private func decodeNext() throws -> VideoFrame? {
        lock.lock()
        defer { lock.unlock() }
        guard var current = state else { return nil }
        defer { state = current }
        while let sample = current.output.copyNextSampleBuffer() {
            guard let stored = CMSampleBufferGetImageBuffer(sample) else { continue }
            let timestamp = CMSampleBufferGetPresentationTimeStamp(sample)
            let origin = current.firstTimestamp ?? timestamp
            current.firstTimestamp = origin
            guard let upright = Self.upright(stored, orientation: current.orientation, renderer: renderer) else {
                throw MovieFrameSource.SourceError.cannotRotate
            }
            let index = current.frameIndex
            current.frameIndex += 1
            let size = PixelSize(width: Double(CVPixelBufferGetWidth(upright)), height: Double(CVPixelBufferGetHeight(upright)))
            return VideoFrame(index: index, timestamp: CMTimeGetSeconds(CMTimeSubtract(timestamp, origin)), size: size,
                              payload: .image(PlatformImage(upright)))
        }
        if current.reader.status == .failed {
            throw MovieFrameSource.SourceError.cannotRead(current.reader.error.map { String(describing: $0) } ?? "decoding failed")
        }
        return nil
    }

    /// The frame as it should be seen. Frames stored upright are passed through untouched.
    private static func upright(_ stored: CVPixelBuffer, orientation: MovieOrientation, renderer: CIContext) -> CVPixelBuffer? {
        let turn: CGImagePropertyOrientation
        switch orientation {
        case .upright: return stored
        case .quarterTurnClockwise: turn = .right             // "rotate it 90° clockwise to present it"
        case .halfTurn: turn = .down
        case .quarterTurnCounterClockwise: turn = .left
        }
        let turned = CIImage(cvPixelBuffer: stored).oriented(turn)
        let extent = turned.extent
        let attributes: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var created: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, Int(extent.width.rounded()), Int(extent.height.rounded()),
                                         kCVPixelFormatType_32BGRA, attributes as CFDictionary, &created)
        guard status == kCVReturnSuccess, let created else { return nil }
        // Draw with the picture's corner at the buffer's corner, wherever the turn left it.
        renderer.render(turned.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y)), to: created)
        return created
    }
}
#endif
