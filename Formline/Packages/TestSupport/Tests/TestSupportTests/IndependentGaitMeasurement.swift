import Core
import Foundation
import TestSupport      // deliberately NOT @testable: everything here uses only what a consumer of the package can see

/// A second, independent reading of a synthetic clip, written from the wording of spec §4.2 and §4.6 and from
/// nothing else: it looks only at the PIXELS of `SyntheticRun.cleanTrack` plus the capture metadata a pipeline
/// would have (gravity, belt speed, runner height and leg length, standing calibration). It never calls the
/// generator's own model, definitions or measurement helpers, and it reads nothing from `SyntheticRun.truth`.
///
/// **How contacts are found.** A foot is on the ground while one of its sole points (heel or big toe) does not
/// move relative to the ground: on a treadmill "the ground" is the belt, which slides backward at the entered belt
/// speed. Initial contact is the start of such a planted run, toe-off its end. Sampled at 1000 fps this brackets
/// each event to one frame; the sub-frame instant comes from the way the point approaches/leaves its resting
/// place (distance ∝ time², because position and velocity are continuous).
struct IndependentGaitMeasurement {
    struct Contact {
        var side: BodySide
        var passIndex: Int
        /// Sub-frame estimates, seconds from clip start. `nil` when the event is outside the pass.
        var initialContact: Double?
        var toeOff: Double?
        /// Positions in `frames` of the first and last planted frame.
        var firstPlantedFrame: Int
        var lastPlantedFrame: Int
    }

    struct Pass {
        var frames: Range<Int>
        var direction: TravelDirection
        var nearSide: BodySide
    }

    let frames: [PoseFrame]
    let passes: [Pass]
    /// Unit vectors in image space: towards the ground, and horizontal towards image-right.
    let down: Vector2
    let right: Vector2
    let metersPerPixel: Double
    /// Belt speed in pixels per second (0 overground).
    let beltPixelsPerSecond: Double
    private(set) var contacts: [Contact] = []

    /// Two sole points closer than this between consecutive frames count as "not moved", pixels.
    static let stationaryTolerance = 1e-6

    init(run: SyntheticRun) {
        frames = run.cleanTrack.frames
        let gravity = run.capture.gravityDown
        down = gravity / gravity.length
        right = Vector2(x: down.y, y: -down.x)
        // Scale as a pipeline gets it, spec §4.1: "User height vs standing pixel height from the calibration step.
        // Pixel height = ankle→nose distance + a head offset of 0.06 × height" — so height spans ankle→nose ÷ 0.94.
        if let calibration = run.capture.calibration, calibration.ankleToNosePixels > 0, let height = run.profile.heightMeters {
            metersPerPixel = 0.94 * height / calibration.ankleToNosePixels
        } else {
            metersPerPixel = .nan       // no calibration, no scale: lengths cannot be measured
        }
        beltPixelsPerSecond = (run.capture.treadmillBeltSpeedMetersPerSecond ?? 0) / metersPerPixel
        passes = Self.findPasses(frames: frames, fps: run.cleanTrack.nominalFPS, right: right, treadmill: run.capture.environment == .treadmill)
        for (index, pass) in passes.enumerated() {
            for side in BodySide.allCases {
                contacts += findContacts(side: side, pass: pass, passIndex: index)
            }
        }
        contacts.sort { ($0.initialContact ?? frames[$0.firstPlantedFrame].timestamp) < ($1.initialContact ?? frames[$1.firstPlantedFrame].timestamp) }
    }

    // MARK: Passes, direction and near side — from the picture alone

    /// A pass is a run of frames with no gap in time. Its direction is the way the hips travel (overground) or the
    /// way the nose points (treadmill); its near side is the side whose joints the detector is surer about.
    private static func findPasses(frames: [PoseFrame], fps: Double, right: Vector2, treadmill: Bool) -> [Pass] {
        var ranges: [Range<Int>] = []
        var start = 0
        for index in frames.indices.dropFirst() where frames[index].timestamp - frames[index - 1].timestamp > 1.5 / fps {
            ranges.append(start..<index)
            start = index
        }
        if !frames.isEmpty { ranges.append(start..<frames.count) }
        return ranges.compactMap { range in
            let slice = frames[range]
            guard let first = slice.first, let last = slice.last else { return nil }
            var heading = 0.0
            if treadmill {
                for frame in slice {
                    if let nose = frame.position(.nose), let neck = frame.position(.neck) { heading += (nose - neck).dot(right) }
                }
            } else if let a = first.position(.root), let b = last.position(.root) {
                heading = (b - a).dot(right)
            }
            var confidence: [BodySide: Double] = [.left: 0, .right: 0]
            for frame in slice {
                for side in BodySide.allCases {
                    confidence[side, default: 0] += frame.confidence(.hip(side)) + frame.confidence(.knee(side)) + frame.confidence(.ankle(side))
                }
            }
            let near: BodySide = (confidence[.left] ?? 0) > (confidence[.right] ?? 0) ? .left : .right
            return Pass(frames: range, direction: heading >= 0 ? .leftToRight : .rightToLeft, nearSide: near)
        }
    }

    // MARK: Coordinates

    func forward(_ pass: Pass) -> Vector2 { right * pass.direction.sign }

    /// Position of a point relative to the GROUND (the belt on a treadmill), pixels: (along image-right, down).
    func groundRelative(_ point: Vector2, at time: Double, pass: Pass) -> Vector2 {
        // A point resting on the belt drifts backward at belt speed; add that drift back.
        Vector2(x: point.dot(right) + pass.direction.sign * beltPixelsPerSecond * time, y: point.dot(down))
    }

    // MARK: Contacts

    private func findContacts(side: BodySide, pass: Pass, passIndex: Int) -> [Contact] {
        let indices = Array(pass.frames)
        func series(_ joint: JointName) -> [Vector2?] {
            indices.map { index in frames[index].position(joint).map { groundRelative($0, at: frames[index].timestamp, pass: pass) } }
        }
        let heel = series(.heel(side))
        let toe = series(.bigToe(side))
        func planted(_ points: [Vector2?]) -> [Bool] {
            var result = [Bool](repeating: false, count: points.count)
            for i in points.indices.dropFirst() {
                guard let a = points[i - 1], let b = points[i], a.distance(to: b) < Self.stationaryTolerance else { continue }
                result[i - 1] = true
                result[i] = true
            }
            return result
        }
        let heelPlanted = planted(heel)
        let toePlanted = planted(toe)
        var found: [Contact] = []
        var runStart: Int?
        for i in 0...indices.count {
            let onGround = i < indices.count && (heelPlanted[i] || toePlanted[i])
            if onGround, runStart == nil { runStart = i }
            guard !onGround, let start = runStart else { continue }
            runStart = nil
            let end = i - 1
            // The landing point is whichever sole point is planted first; the take-off point the one planted last.
            let landing = heelPlanted[start] ? heel : toe
            let takeOff = toePlanted[end] ? toe : heel
            // An event is only known when the WHOLE sole was in the picture around it: a foot that is already
            // planted beyond the edge of the frame must not be mistaken for a landing when its other end shows up.
            func soleVisible(_ range: ClosedRange<Int>) -> Bool {
                range.lowerBound >= 0 && range.upperBound < indices.count && range.allSatisfy { heel[$0] != nil && toe[$0] != nil }
            }
            var contactTime: Double?
            if soleVisible((start - 2)...start) {
                let before = frames[indices[start - 1]].timestamp
                let estimate = Self.eventTime(resting: landing[start], near: landing[start - 1], far: landing[start - 2],
                                              nearTime: before, farTime: frames[indices[start - 2]].timestamp)
                // The event is certainly after the last moving frame and not after the first planted one.
                contactTime = min(frames[indices[start]].timestamp, max(before, estimate ?? before))
            }
            var toeOffTime: Double?
            if soleVisible(end...(end + 2)) {
                let after = frames[indices[end + 1]].timestamp
                let estimate = Self.eventTime(resting: takeOff[end], near: takeOff[end + 1], far: takeOff[end + 2],
                                              nearTime: after, farTime: frames[indices[end + 2]].timestamp)
                toeOffTime = max(frames[indices[end]].timestamp, min(after, estimate ?? after))
            }
            found.append(Contact(side: side, passIndex: passIndex, initialContact: contactTime, toeOff: toeOffTime,
                                 firstPlantedFrame: indices[start], lastPlantedFrame: indices[end]))
        }
        return found
    }

    /// The instant a point reaches (or leaves) its resting place, from two samples on the moving side.
    /// With continuous velocity the distance from the resting place grows as (time from the event)², so
    /// `√distance` is linear in time and extrapolates to zero at the event.
    private static func eventTime(resting: Vector2?, near: Vector2?, far: Vector2?, nearTime: Double, farTime: Double) -> Double? {
        guard let resting, let near, let far else { return nil }
        let a = near.distance(to: resting).squareRoot()
        let b = far.distance(to: resting).squareRoot()
        guard b > a, a >= 0 else { return nil }
        // a = c·|tNear − t0|, b = c·|tFar − t0|  ⇒  t0 = tNear + (tNear − tFar)·a/(b − a)
        return nearTime + (nearTime - farTime) * a / (b - a)
    }

    // MARK: Sampling between frames

    /// Position in `frames` of the first frame of the pass at or after `time` (binary search; timestamps ascend).
    private func firstFrame(atOrAfter time: Double, in pass: Pass) -> Int? {
        var low = pass.frames.lowerBound
        var high = pass.frames.upperBound
        while low < high {
            let middle = (low + high) / 2
            if frames[middle].timestamp < time { low = middle + 1 } else { high = middle }
        }
        return low < pass.frames.upperBound ? low : nil
    }

    /// A joint at an arbitrary time inside a pass, by linear interpolation between the two neighbouring frames.
    func position(_ joint: JointName, at time: Double, pass: Pass) -> Vector2? {
        guard let after = firstFrame(atOrAfter: time, in: pass) else { return nil }
        guard after > pass.frames.lowerBound, frames[after].timestamp > time else { return frames[after].position(joint) }
        let a = frames[after - 1]
        let b = frames[after]
        guard let pa = a.position(joint), let pb = b.position(joint) else { return nil }
        let s = (time - a.timestamp) / (b.timestamp - a.timestamp)
        return pa + (pb - pa) * s
    }

    func midpoint(_ a: JointName, _ b: JointName, at time: Double, pass: Pass) -> Vector2? {
        guard let pa = position(a, at: time, pass: pass), let pb = position(b, at: time, pass: pass) else { return nil }
        return (pa + pb) / 2
    }
}

// MARK: - Spec §4.2, one function per row, in image space

extension IndependentGaitMeasurement {
    /// "x(heel or ankle) − x(hipMid) at IC, along travel", metres.
    func footLandingMeters(_ contact: Contact) -> Double? {
        let pass = passes[contact.passIndex]
        guard let time = contact.initialContact, let heel = position(.heel(contact.side), at: time, pass: pass),
              let hipMid = midpoint(.leftHip, .rightHip, at: time, pass: pass) else { return nil }
        return (heel - hipMid).dot(forward(pass)) * metersPerPixel
    }

    /// "knee→ankle vs gravity; + = ankle ahead", degrees.
    func shankAngleDegrees(_ contact: Contact) -> Double? {
        let pass = passes[contact.passIndex]
        guard let time = contact.initialContact, let knee = position(.knee(contact.side), at: time, pass: pass),
              let ankle = position(.ankle(contact.side), at: time, pass: pass) else { return nil }
        let shank = ankle - knee
        return atan2(shank.dot(forward(pass)), shank.dot(down)) * 180 / Double.pi
    }

    /// "180° − ∠(hip, knee, ankle)", degrees, at any time.
    func kneeFlexionDegrees(side: BodySide, at time: Double, pass: Pass) -> Double? {
        guard let hip = position(.hip(side), at: time, pass: pass), let knee = position(.knee(side), at: time, pass: pass),
              let ankle = position(.ankle(side), at: time, pass: pass) else { return nil }
        let u = hip - knee
        let v = ankle - knee
        let cosine = u.dot(v) / (u.length * v.length)
        return 180 - acos(min(1, max(-1, cosine))) * 180 / Double.pi
    }

    /// "max of S4 over IC..TO", degrees: the largest sample at the frames of the stance.
    func peakStanceKneeFlexionDegrees(_ contact: Contact) -> Double? {
        let pass = passes[contact.passIndex]
        guard contact.initialContact != nil, contact.toeOff != nil else { return nil }
        return (contact.firstPlantedFrame...contact.lastPlantedFrame)
            .compactMap { kneeFlexionDegrees(side: contact.side, at: frames[$0].timestamp, pass: pass) }.max()
    }

    /// "hipMid→shoulderMid vs gravity; + = forward", degrees, at one frame.
    func trunkLeanDegrees(frame index: Int, pass: Pass) -> Double? {
        guard let hip = frames[index].hipMid?.position, let shoulder = frames[index].shoulderMid?.position else { return nil }
        let trunk = shoulder - hip
        return atan2(trunk.dot(forward(pass)), -trunk.dot(down)) * 180 / Double.pi
    }

    /// "mean over stance of hipMid→shoulderMid vs gravity": the plain mean over the frames of the stance.
    func meanStanceTrunkLeanDegrees(_ contact: Contact) -> Double? {
        let pass = passes[contact.passIndex]
        guard contact.initialContact != nil, contact.toeOff != nil else { return nil }
        let samples = (contact.firstPlantedFrame...contact.lastPlantedFrame).compactMap { trunkLeanDegrees(frame: $0, pass: pass) }
        return samples.isEmpty ? nil : samples.reduce(0, +) / Double(samples.count)
    }

    /// Heel→toe against the ground line at a time, degrees; positive = toe higher than the heel.
    func footAngleDegrees(side: BodySide, at time: Double, pass: Pass) -> Double? {
        guard let heel = position(.heel(side), at: time, pass: pass), let toe = position(.bigToe(side), at: time, pass: pass) else { return nil }
        let sole = toe - heel
        return atan2(-sole.dot(down), sole.dot(forward(pass))) * 180 / Double.pi
    }

    /// "per-step hipMid peak-to-trough (cm)" between two consecutive initial contacts.
    func verticalOscillationCm(from start: Double, to end: Double, pass: Pass) -> Double? {
        let heights = pass.frames.filter { frames[$0].timestamp >= start && frames[$0].timestamp <= end }
            .compactMap { frames[$0].hipMid.map { -$0.position.dot(down) } }
        guard let highest = heights.max(), let lowest = heights.min() else { return nil }
        return (highest - lowest) * metersPerPixel * 100
    }

    /// "overground: hipMid travel ÷ time (scaled)", m/s, pooled over passes.
    func overgroundSpeed() -> Double? {
        var travel = 0.0
        var seconds = 0.0
        for pass in passes {
            let withHips = pass.frames.filter { frames[$0].hipMid != nil }
            guard let first = withHips.first, let last = withHips.last, last > first,
                  let a = frames[first].hipMid?.position, let b = frames[last].hipMid?.position else { continue }
            travel += (b - a).dot(forward(pass)) * metersPerPixel
            seconds += frames[last].timestamp - frames[first].timestamp
        }
        return seconds > 0 ? travel / seconds : nil
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }
}
