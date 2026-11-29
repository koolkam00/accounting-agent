import Core
import Foundation

/// Side-view clips: plans the passes, samples the continuous model at frame times, projects, applies the detector
/// model, and assembles ground truth.
struct SideViewGenerator: SyntheticViewGenerating {
    let config: SyntheticRunnerConfig

    /// Frames of one pass that are in view, as positions in the clean track.
    private struct PassFrames {
        var placement: PassPlacement
        var cleanRange: Range<Int>
    }

    func generate() throws -> SyntheticRun {
        let model = try SagittalRunnerModel(parameters: config.modelParameters)
        let projection = SideCameraProjection(imageSize: config.imageSize, pixelsPerMeter: config.resolvedPixelsPerMeter,
                                              runnerHeight: config.runnerHeightMeters, yawDegrees: config.cameraYawDegrees,
                                              rollDegrees: config.cameraRollDegrees)
        let detector = DetectorModel(config: config)
        let placements = passPlacements(projection: projection)

        // 1. Noise-free frames, pass by pass.
        var cleanFrames: [PoseFrame] = []
        cleanFrames.reserveCapacity(config.frameCount)
        var passes: [PassFrames] = []
        var currentPass: Int?
        for index in 0..<config.frameCount {
            let time = Double(index) / config.fps
            let passIndex = nearestPass(to: time, in: placements)
            let placement = placements[passIndex]
            let hip = ModelJoint(name: .root, position: model.pelvis.position(at: time), lateral: 0)
            guard projection.contains(placement.pixel(hip, at: time, projection: projection)) else { continue }
            let frame = cleanFrame(index: index, time: time, pose: model.pose(at: time), dimensions: model.dimensions,
                                   placement: placement, projection: projection, detector: detector)
            if currentPass == passIndex, !passes.isEmpty {
                passes[passes.count - 1].cleanRange = passes[passes.count - 1].cleanRange.lowerBound..<(cleanFrames.count + 1)
            } else {
                passes.append(PassFrames(placement: placement, cleanRange: cleanFrames.count..<(cleanFrames.count + 1)))
                currentPass = passIndex
            }
            cleanFrames.append(frame)
        }

        // 2. What the detector reports: frame dropout, then per-joint dropout, noise and confidence jitter.
        var generator = SeededGenerator(seed: config.seed)
        var noisyFrames: [PoseFrame] = []
        noisyFrames.reserveCapacity(cleanFrames.count)
        var noisyPositionOfClean = [Int?](repeating: nil, count: cleanFrames.count)
        for pass in passes {
            for cleanIndex in pass.cleanRange {
                if config.frameDropoutProbability > 0, generator.nextUniform() < config.frameDropoutProbability { continue }
                noisyPositionOfClean[cleanIndex] = noisyFrames.count
                noisyFrames.append(degrade(cleanFrames[cleanIndex], nearSide: pass.placement.nearSide, detector: detector, using: &generator))
            }
        }

        let track = PoseTrack(frames: noisyFrames, nominalFPS: config.fps, imageSize: config.imageSize,
                              hasFootKeypoints: config.includeFootKeypoints, source: .synthetic)
        let cleanTrack = PoseTrack(frames: cleanFrames, nominalFPS: config.fps, imageSize: config.imageSize,
                                   hasFootKeypoints: config.includeFootKeypoints, source: .synthetic)

        // 3. Ground truth.
        let truth = groundTruth(model: model, passes: passes, cleanFrames: cleanFrames, noisyFrames: noisyFrames,
                                noisyPositionOfClean: noisyPositionOfClean)

        // 4. Standing calibration and capture metadata.
        let standingPlacement = PassPlacement(direction: placements[0].direction, motion: .treadmill(speed: 0))
        let standing = standingCalibration(model: model, placement: standingPlacement, projection: projection, detector: detector)
        let capture = captureMetadata(projection: projection, firstNearSide: placements[0].nearSide, calibration: standing.calibration)
        return SyntheticRun(config: config, track: track, cleanTrack: cleanTrack, truth: truth, capture: capture,
                            profile: config.runnerProfile, standingFrames: standing.frames, standingCalibration: standing.calibration)
    }

    // MARK: Passes

    /// Treadmill: one placement. Outdoor: `passCount` crossings, each centred on the image, separated by the gap.
    private func passPlacements(projection: SideCameraProjection) -> [PassPlacement] {
        switch config.environment {
        case .treadmill:
            let direction: TravelDirection = config.treadmillNearSide == .right ? .leftToRight : .rightToLeft
            return [PassPlacement(direction: direction, motion: .treadmill(speed: config.speedMetersPerSecond))]
        case .outdoor:
            let halfCrossing = config.imageSize.width / (2 * projection.pixelsPerMeter * projection.cosYaw * config.speedMetersPerSecond)
            var placements: [PassPlacement] = []
            var centre = config.leadInSeconds + halfCrossing
            for pass in 0..<config.passCount {
                let reversed = config.alternatingDirections && pass % 2 == 1
                let first = config.firstPassDirection
                let direction: TravelDirection = reversed ? (first == .leftToRight ? .rightToLeft : .leftToRight) : first
                placements.append(PassPlacement(direction: direction, motion: .overground(speed: config.speedMetersPerSecond, centreTime: centre)))
                centre += 2 * halfCrossing + config.gapSeconds
            }
            return placements
        }
    }

    private func nearestPass(to time: Double, in placements: [PassPlacement]) -> Int {
        var best = 0
        var bestDistance = Double.infinity
        for (index, placement) in placements.enumerated() {
            guard case .overground(_, let centreTime) = placement.motion else { return 0 }
            let distance = abs(time - centreTime)
            if distance < bestDistance {
                bestDistance = distance
                best = index
            }
        }
        return best
    }

    // MARK: Frames

    private func cleanFrame(index: Int, time: Double, pose: SagittalPose, dimensions: BodyDimensions, placement: PassPlacement,
                            projection: SideCameraProjection, detector: DetectorModel) -> PoseFrame {
        var joints: [JointName: Keypoint] = [:]
        joints.reserveCapacity(25)
        for joint in pose.joints(dimensions: dimensions, includeFoot: config.includeFootKeypoints) {
            let pixel = placement.pixel(joint, at: time, projection: projection)
            // A detector cannot report a joint that is outside the picture.
            guard projection.contains(pixel) else { continue }
            joints[joint.name] = Keypoint(x: pixel.x, y: pixel.y, confidence: detector.confidence(of: joint, in: pose, nearSide: placement.nearSide))
        }
        return PoseFrame(index: index, timestamp: time, joints: joints)
    }

    /// Joints are visited in `JointName.allCases` order so the random stream never depends on dictionary order.
    private func degrade(_ frame: PoseFrame, nearSide: BodySide, detector: DetectorModel, using generator: inout SeededGenerator) -> PoseFrame {
        var joints: [JointName: Keypoint] = [:]
        joints.reserveCapacity(frame.joints.count)
        for name in JointName.allCases {
            guard let clean = frame.joints[name] else { continue }
            let isFar = name.side.map { $0 != nearSide } ?? false
            if let keypoint = detector.degrade(clean, isFarSide: isFar, using: &generator) {
                joints[name] = keypoint
            }
        }
        return PoseFrame(index: frame.index, timestamp: frame.timestamp, joints: joints)
    }

    // MARK: Ground truth

    private func groundTruth(model: SagittalRunnerModel, passes: [PassFrames], cleanFrames: [PoseFrame], noisyFrames: [PoseFrame],
                             noisyPositionOfClean: [Int?]) -> SyntheticGroundTruth {
        let measurement = GroundTruthMeasurement(model: model, legLengthMeters: config.legLengthMeters, environment: config.environment,
                                                 beltSpeed: config.speedMetersPerSecond)
        var windows: [GroundTruthMeasurement.PassWindow] = []
        var runPasses: [RunPass] = []
        var events: [GaitEvent] = []
        for pass in passes {
            guard let firstClean = cleanFrames[pass.cleanRange].first, let lastClean = cleanFrames[pass.cleanRange].last else { continue }
            // Positions in the delivered track of this pass's surviving frames (ascending).
            let delivered = pass.cleanRange.compactMap { noisyPositionOfClean[$0] }
            // A pass of which the detector delivered nothing (every frame dropped) is not in the track at all:
            // it gets no `RunPass`, no events (their frame indices would point at nothing) and no share in the values.
            guard let firstDelivered = delivered.first, let lastDelivered = delivered.last else { continue }
            let window = GroundTruthMeasurement.PassWindow(start: firstClean.timestamp, end: lastClean.timestamp, nearSide: pass.placement.nearSide)
            windows.append(window)
            runPasses.append(RunPass(index: runPasses.count, firstFrameIndex: firstDelivered, lastFrameIndex: lastDelivered,
                                     direction: pass.placement.direction, nearSide: pass.placement.nearSide))
            func nearestFrame(to time: Double) -> Int {
                var best = firstDelivered
                for position in delivered where abs(noisyFrames[position].timestamp - time) < abs(noisyFrames[best].timestamp - time) {
                    best = position
                }
                return best
            }
            for contact in measurement.contacts(in: window) {
                events.append(GaitEvent(kind: .initialContact, side: contact.side, frameIndex: nearestFrame(to: contact.initialContact),
                                        time: contact.initialContact, keypointConfidence: 1))
            }
            for side in BodySide.allCases {
                for time in measurement.toeOffs(in: window, side: side) {
                    events.append(GaitEvent(kind: .toeOff, side: side, frameIndex: nearestFrame(to: time), time: time, keypointConfidence: 1))
                }
            }
        }
        events.sort { ($0.time, $0.side.rawValue, $0.kind.rawValue) < ($1.time, $1.side.rawValue, $1.kind.rawValue) }

        let values = measurement.values(for: windows)
        // The strike angle is a property of the gait; report it even when no near-side contact is in view.
        let firstNearSide = passes.first?.placement.nearSide ?? .right
        let strikeAngle = values[.footStrikeAngle]
            ?? measurement.footStrikeAngleDegrees(side: firstNearSide, at: model.timing.initialContact(firstNearSide, index: 0))
        return SyntheticGroundTruth(events: events, passes: runPasses, metersPerPixel: 1 / config.resolvedPixelsPerMeter, values: values,
                                    footStrikePattern: GroundTruthDefinitions.footStrikePattern(strikeAngleDegrees: strikeAngle))
    }
}
