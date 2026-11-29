import Core
import XCTest
@testable import GaitKit

/// The detection rules of spec §4.6.2–3 on hand-built signals whose answers are known exactly.
///
/// Units: running speed 1000 px/s, leg length 300 px, 240 samples per second. So the toe-off threshold
/// (0.5 leg lengths/s) is 150 px/s, "settled" (0.15 leg lengths/s) is 45 px/s, swing is > 750 px/s, the ankle
/// contact speed (0.40) is 400 px/s, the FootPose contact speed (0.20) is 200 px/s and the contact height band
/// (0.035 leg lengths) is 10.5 px.
final class FootEventDetectorTests: XCTestCase {
    private let runningSpeed = 1000.0
    private let legLength = 300.0
    private let dt = 1.0 / 240.0

    /// Signals from closures of time. `lowness` is in pixels (larger = lower).
    private func signals(duration: Double, joint: JointName = .rightAnkle,
                         lowness: (Double) -> Double, descent: (Double) -> Double, forward: (Double) -> Double,
                         rise: (Double) -> Double, pushForward: ((Double) -> Double)? = nil) -> FootSignals {
        let count = Int((duration / dt).rounded()) + 1
        let times = (0..<count).map { Double($0) * dt }
        return FootSignals(times: times, dt: dt, halfWindow: 8,
                           landingLowness: times.map(lowness), landingDescentSpeed: times.map(descent), landingForwardSpeed: times.map(forward),
                           landingJoint: [JointName](repeating: joint, count: count),
                           pushOffRiseSpeed: times.map(rise), pushOffForwardSpeed: times.map { pushForward?($0) ?? forward($0) }, pushOffJoint: joint)
    }

    /// One stride of an ankle: swinging at 2000 px/s, slowing linearly to 0 between 0.160 s and 0.200 s (so it
    /// passes 400 px/s at exactly 0.192 s), descending at 150 px/s until it settles at 0.230 s (within the
    /// 10.5 px height band from 0.160 s on); from 0.320 s it rises at 300 px/s (heel-off) and its forward speed
    /// climbs linearly from 0 at 0.360 s to 2000 px/s at 0.460 s (so it passes 900 px/s at exactly 0.405 s).
    private func ankleStride(rise: ((Double) -> Double)? = nil) -> FootSignals {
        func descent(_ t: Double) -> Double { t < 0.230 ? 150 : 0 }
        func lowness(_ t: Double) -> Double { t < 0.230 ? 500 - 150 * (0.230 - t) : 500 }
        func forward(_ t: Double) -> Double {
            if t < 0.160 { return 2000 }
            if t < 0.200 { return 2000 * (0.200 - t) / 0.040 }
            if t < 0.360 { return 0 }
            return min(2000, 2000 * (t - 0.360) / 0.100)
        }
        return signals(duration: 0.6, lowness: lowness, descent: descent, forward: forward, rise: rise ?? { $0 >= 0.320 ? 300 : 0 })
    }

    private func detect(_ signals: FootSignals, footKeypoints: Bool = false, configuration: GaitConfiguration = GaitConfiguration()) -> [DetectedContact] {
        FootEventDetector(configuration: configuration, usesFootKeypoints: footKeypoints).contacts(in: signals, runningSpeed: runningSpeed, legLength: legLength)
    }

    // MARK: Initial contact

    /// Ankle-only: the contact is where the forward speed passes 0.40 × running speed, interpolated between
    /// frames — 0.192 s here, not the 0.230 s at which the ankle's descent stops.
    func testAnkleContactIsTimedByTheForwardSpeedCrossingInterpolatedBetweenFrames() throws {
        let contacts = detect(ankleStride())
        XCTAssertEqual(contacts.count, 1)
        let contact = try XCTUnwrap(contacts.first)
        XCTAssertEqual(contact.initialContact.time, 0.192, accuracy: 1e-9)
        XCTAssertEqual(contact.initialContact.joint, .rightAnkle)
        // 0.192 s is not a sample time (0.192 × 240 = 46.08): the answer is sub-frame.
        XCTAssertNotEqual((contact.initialContact.time / dt).rounded() * dt, contact.initialContact.time)
    }

    /// "at its local minimum vertical position": when the forward speed dies early (a toe-first landing seen
    /// from the ankle), contact waits until the ankle is within 0.035 leg lengths (10.5 px) of where it settles:
    /// 10.5 px at 300 px/s is 35 ms before 0.230 s.
    func testAnkleContactIsNotBeforeTheAnkleIsNearItsLowestPosition() throws {
        func forward(_ t: Double) -> Double { t < 0.100 ? 2000 : (t < 0.140 ? 2000 * (0.140 - t) / 0.040 : (t < 0.360 ? 0 : min(2000, 2000 * (t - 0.360) / 0.100))) }
        let early = signals(duration: 0.6, lowness: { $0 < 0.230 ? 500 - 300 * (0.230 - $0) : 500 }, descent: { $0 < 0.230 ? 300 : 0 },
                            forward: forward, rise: { $0 >= 0.320 ? 300 : 0 })
        let contact = try XCTUnwrap(detect(early).first)
        XCTAssertEqual(contact.initialContact.time, 0.230 - 10.5 / 300, accuracy: 1e-9)
        // With the band at 0 the contact is the settling instant itself: the spec's literal reading for an ankle.
        var literal = GaitConfiguration()
        literal.contactHeightLegLengths = 0
        let settled = try XCTUnwrap(detect(early, configuration: literal).first)
        XCTAssertEqual(settled.initialContact.time, 0.230, accuracy: dt)
    }

    /// Both criteria are needed: a foot that slows down but keeps descending has not landed, and neither has one
    /// that stops descending while still travelling.
    func testContactNeedsBothTheVerticalAndTheHorizontalCriterion() {
        let stillFalling = signals(duration: 0.5, lowness: { 300 * $0 }, descent: { _ in 300 },
                                   forward: { $0 < 0.1 ? 2000 : 0 }, rise: { _ in 0 })
        XCTAssertTrue(detect(stillFalling).isEmpty)
        let stillTravelling = signals(duration: 0.5, lowness: { _ in 500 }, descent: { _ in 0 },
                                      forward: { $0 < 0.1 ? 2000 : 600 }, rise: { _ in 0 })
        XCTAssertTrue(detect(stillTravelling).isEmpty)
    }

    /// A contact must follow a swing: a foot that is planted from the first sample yields nothing until it has
    /// swung, so noise on a planted foot cannot invent contacts.
    func testNoContactWithoutAPrecedingSwing() {
        let planted = signals(duration: 0.5, lowness: { _ in 500 }, descent: { _ in 0 }, forward: { 30 * sin($0 * 90) }, rise: { _ in 0 })
        XCTAssertTrue(detect(planted).isEmpty)
        XCTAssertTrue(detect(planted, footKeypoints: true).isEmpty)
    }

    func testDegenerateInputsGiveNoContacts() {
        let stride = ankleStride()
        let detector = FootEventDetector(configuration: GaitConfiguration(), usesFootKeypoints: false)
        XCTAssertTrue(detector.contacts(in: stride, runningSpeed: 0, legLength: legLength).isEmpty)
        XCTAssertTrue(detector.contacts(in: stride, runningSpeed: runningSpeed, legLength: 0).isEmpty)
        let empty = signals(duration: 0, lowness: { _ in 0 }, descent: { _ in 0 }, forward: { _ in 0 }, rise: { _ in 0 })
        XCTAssertTrue(detector.contacts(in: empty, runningSpeed: runningSpeed, legLength: legLength).isEmpty)
    }

    // MARK: Toe-off

    /// Ankle-only default: the vertical criterion is the gate (heel-off at 0.320 s); the toe-off is where the
    /// ankle's forward speed reaches 0.90 × running speed — 0.405 s.
    func testRefinedAnkleToeOffIsTimedByForwardSpeedAfterTheVerticalGate() throws {
        let contact = try XCTUnwrap(detect(ankleStride()).first)
        XCTAssertEqual(try XCTUnwrap(contact.toeOff).time, 0.405, accuracy: 1e-9)
        XCTAssertEqual(contact.toeOff?.joint, .rightAnkle)
    }

    /// The gate is real: if the ankle never rises faster than 0.5 leg lengths/s there is no toe-off.
    func testRefinedAnkleToeOffNeedsTheVerticalCriterion() throws {
        let contact = try XCTUnwrap(detect(ankleStride(rise: { _ in 100 })).first)
        XCTAssertNil(contact.toeOff)
        // And the forward speed is real too: rising without ever catching up is no toe-off either.
        func forward(_ t: Double) -> Double { t < 0.160 ? 2000 : (t < 0.200 ? 2000 * (0.200 - t) / 0.040 : 0) }
        let neverLeaves = signals(duration: 0.6, lowness: { $0 < 0.230 ? 500 - 300 * (0.230 - $0) : 500 }, descent: { $0 < 0.230 ? 300 : 0 },
                                  forward: forward, rise: { $0 >= 0.320 ? 300 : 0 })
        XCTAssertNil(try XCTUnwrap(detect(neverLeaves).first).toeOff)
    }

    /// Literal spec rule on the ankle: "vertical velocity exceeds a threshold (default 0.5 leg-lengths/s)" — the
    /// crossing of 150 px/s, interpolated. Here the rise speed ramps from 0 at 0.300 s to 300 px/s at 0.340 s,
    /// so it crosses 150 px/s at exactly 0.320 s.
    func testLiteralToeOffIsTheInterpolatedThresholdCrossing() throws {
        var literal = GaitConfiguration()
        literal.refinesAnkleToeOffWithForwardSpeed = false
        let stride = ankleStride(rise: { min(300, max(0, 300 * ($0 - 0.300) / 0.040)) })
        let contact = try XCTUnwrap(detect(stride, configuration: literal).first)
        XCTAssertEqual(try XCTUnwrap(contact.toeOff).time, 0.320, accuracy: 1e-9)
        // The threshold is configurable: 0.75 leg lengths/s = 225 px/s is crossed at 0.330 s.
        literal.toeOffVerticalSpeedLegLengthsPerSecond = 0.75
        XCTAssertEqual(try XCTUnwrap(try XCTUnwrap(detect(stride, configuration: literal).first).toeOff).time, 0.330, accuracy: 1e-9)
    }

    /// "after ≥ 80 ms of stance": the contact is at 0.192 s, so nothing before 0.272 s can be a toe-off.
    func testToeOffIsNeverEarlierThanEightyMillisecondsOfStance() throws {
        var literal = GaitConfiguration()
        literal.refinesAnkleToeOffWithForwardSpeed = false
        // A burst of upward velocity 20–50 ms after contact (the foot bouncing), then the real rise at 0.320 s.
        let bounce = ankleStride(rise: { ($0 >= 0.212 && $0 < 0.242) || $0 >= 0.320 ? 300 : 0 })
        XCTAssertEqual(try XCTUnwrap(try XCTUnwrap(detect(bounce, configuration: literal).first).toeOff).time, 0.320, accuracy: dt)
        // Rising continuously from 30 ms after contact: the toe-off is clamped to exactly contact + 80 ms.
        let early = ankleStride(rise: { $0 >= 0.222 ? 300 : 0 })
        XCTAssertEqual(try XCTUnwrap(try XCTUnwrap(detect(early, configuration: literal).first).toeOff).time, 0.192 + 0.080, accuracy: 1e-9)
        // The minimum stance is configurable.
        literal.minimumStanceSeconds = 0.100
        XCTAssertEqual(try XCTUnwrap(try XCTUnwrap(detect(early, configuration: literal).first).toeOff).time, 0.192 + 0.100, accuracy: 1e-9)
    }

    /// FootPose: the toe's upward velocity crossing the threshold is the toe-off, but only once the toe has
    /// started to travel — an upward blip on a planted toe (noise) is not a toe-off.
    func testFootKeypointToeOffIgnoresVerticalNoiseOnAPlantedToe() throws {
        // Heel/toe composite landing at 0.200 s (forward speed passes 200 px/s at 0.196 s). The toe is planted
        // until 0.400 s, then travels (0 → 2000 px/s over 20 ms) and rises (0 → 400 px/s over 20 ms: 150 px/s at 0.4075 s).
        func forward(_ t: Double) -> Double {
            if t < 0.160 { return 2000 }
            if t < 0.200 { return 2000 * (0.200 - t) / 0.040 }
            if t < 0.400 { return 0 }
            return min(2000, 2000 * (t - 0.400) / 0.020)
        }
        func rise(_ t: Double) -> Double {
            if t >= 0.300, t < 0.310 { return 400 }                         // noise: the toe has not moved
            return t < 0.400 ? 0 : min(400, 400 * (t - 0.400) / 0.020)
        }
        let foot = signals(duration: 0.6, joint: .rightBigToe, lowness: { $0 < 0.200 ? 500 - 300 * (0.200 - $0) : 500 },
                           descent: { $0 < 0.200 ? 300 : 0 }, forward: forward, rise: rise)
        let contact = try XCTUnwrap(detect(foot, footKeypoints: true).first)
        XCTAssertEqual(contact.initialContact.time, 0.196, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(contact.toeOff).time, 0.4075, accuracy: 1e-9)
        XCTAssertEqual(contact.toeOff?.joint, .rightBigToe)
    }

    /// A stance that is still going on when the samples end has no toe-off.
    func testStanceCutOffByTheEndOfTheSamplesHasNoToeOff() throws {
        var stride = ankleStride()
        let keep = stride.times.firstIndex { $0 > 0.30 } ?? stride.times.count
        stride.times = Array(stride.times.prefix(keep))
        stride.landingLowness = Array(stride.landingLowness.prefix(keep))
        stride.landingDescentSpeed = Array(stride.landingDescentSpeed.prefix(keep))
        stride.landingForwardSpeed = Array(stride.landingForwardSpeed.prefix(keep))
        stride.landingJoint = Array(stride.landingJoint.prefix(keep))
        stride.pushOffRiseSpeed = Array(stride.pushOffRiseSpeed.prefix(keep))
        stride.pushOffForwardSpeed = Array(stride.pushOffForwardSpeed.prefix(keep))
        let contact = try XCTUnwrap(detect(stride).first)
        XCTAssertEqual(contact.initialContact.time, 0.192, accuracy: 1e-9)
        XCTAssertNil(contact.toeOff)
    }

    /// Two strides in a row give two contacts, each with its own toe-off, and nothing in between.
    func testConsecutiveStridesAreSeparateContacts() {
        let period = 0.7
        func phase(_ t: Double) -> Double { t.truncatingRemainder(dividingBy: period) }
        let single = ankleStride()
        func sample(_ values: [Double], _ t: Double) -> Double { values[min(values.count - 1, Int((phase(t) / dt).rounded()))] }
        let twoStrides = signals(duration: 1.3, lowness: { sample(single.landingLowness, $0) }, descent: { sample(single.landingDescentSpeed, $0) },
                                 forward: { phase($0) > 0.6 ? 2000 : sample(single.landingForwardSpeed, $0) }, rise: { sample(single.pushOffRiseSpeed, $0) })
        let contacts = detect(twoStrides)
        XCTAssertEqual(contacts.count, 2)
        XCTAssertEqual(contacts.map(\.initialContact.time)[0], 0.192, accuracy: 0.002)
        XCTAssertEqual(contacts.map(\.initialContact.time)[1], 0.892, accuracy: 0.002)
        XCTAssertEqual(contacts.compactMap(\.toeOff).count, 2)
    }
}
