import Core
import TestSupport
import XCTest
@testable import GaitKit

/// Spec §4.6.4 and the structural rejections: every rule is triggered by an input built for it.
final class StepRejectionTests: XCTestCase {
    private func cleanRun() throws -> (run: SyntheticRun, analysis: GaitAnalysis) {
        let run = try SyntheticClips.treadmill(fps: 120, seconds: 5)
        return (run, SyntheticClips.analyze(run))
    }

    private func analyze(_ track: PoseTrack, like run: SyntheticRun, configuration: GaitConfiguration = GaitConfiguration()) -> GaitAnalysis {
        GaitAnalyzer(configuration: configuration).analyze(GaitInput(track: track, capture: run.capture, profile: run.profile))
    }

    func testACleanTreadmillClipRejectsOnlyTheStanceCutOffByTheEndOfTheClip() throws {
        let (_, analysis) = try cleanRun()
        XCTAssertGreaterThanOrEqual(analysis.steps.count, 12)
        let rejected = analysis.steps.filter { !$0.isValid }
        XCTAssertLessThanOrEqual(rejected.count, 1)
        for step in rejected {
            XCTAssertEqual(step.rejection, .incompleteStance)
            XCTAssertEqual(step.index, analysis.steps.count - 1)
        }
        XCTAssertEqual(analysis.validSteps.count, analysis.steps.count - rejected.count)
    }

    // MARK: Critical-frame keypoint confidence < 0.3

    /// "Discard steps where critical-frame keypoint confidence is < 0.3" — at the contact frame.
    func testLowConfidenceAtTheContactFrameRejectsTheStep() throws {
        let (run, reference) = try cleanRun()
        let target = try XCTUnwrap(reference.steps.first { $0.isNearSide && $0.isValid && $0.index > 2 })
        let joint = JointName.ankle(target.side)
        let track = run.track.editingFrame(target.initialContact.frameIndex) { $0.joints[joint]?.confidence = 0.29 }
        let analysis = analyze(track, like: run)
        XCTAssertEqual(analysis.steps.count, reference.steps.count)
        XCTAssertEqual(analysis.steps[target.index].rejection, .lowKeypointConfidence)
        XCTAssertEqual(analysis.steps[target.index].initialContact.keypointConfidence, 0.29, accuracy: 1e-12)
        // Only that step is affected.
        for step in analysis.steps where step.index != target.index {
            XCTAssertEqual(step.rejection, reference.steps[step.index].rejection)
        }
    }

    /// The rule is "< 0.3": exactly 0.3 passes.
    func testConfidenceOfExactlyThePointThreeThresholdIsAccepted() throws {
        let (run, reference) = try cleanRun()
        let target = try XCTUnwrap(reference.steps.first { $0.isNearSide && $0.isValid && $0.index > 2 })
        let track = run.track.editingFrame(target.initialContact.frameIndex) { $0.joints[.ankle(target.side)]?.confidence = 0.3 }
        XCTAssertNil(analyze(track, like: run).steps[target.index].rejection)
    }

    /// The toe-off frame is a critical frame too.
    func testLowConfidenceAtTheToeOffFrameRejectsTheStep() throws {
        let (run, reference) = try cleanRun()
        let target = try XCTUnwrap(reference.steps.first { $0.isValid && $0.index > 2 })
        let toeOff = try XCTUnwrap(target.toeOff)
        let track = run.track.editingFrame(toeOff.frameIndex) { $0.joints[.ankle(target.side)]?.confidence = 0.1 }
        let analysis = analyze(track, like: run)
        XCTAssertEqual(analysis.steps[target.index].rejection, .lowKeypointConfidence)
        XCTAssertEqual(analysis.steps[target.index].toeOff?.keypointConfidence ?? 1, 0.1, accuracy: 1e-12)
    }

    /// A keypoint that was not detected at all in the critical frame has confidence 0.
    func testMissingKeypointAtTheContactFrameRejectsTheStep() throws {
        let (run, reference) = try cleanRun()
        let target = try XCTUnwrap(reference.steps.first { $0.isValid && $0.index > 2 })
        let track = run.track.editingFrame(target.initialContact.frameIndex) { $0.joints[.ankle(target.side)] = nil }
        let analysis = analyze(track, like: run)
        XCTAssertEqual(analysis.steps[target.index].rejection, .lowKeypointConfidence)
        XCTAssertEqual(analysis.steps[target.index].initialContact.keypointConfidence, 0)
        XCTAssertEqual(analysis.steps[target.index].initialContact.time, target.initialContact.time, accuracy: 0.004,
                       "the event itself survives one missing sample")
    }

    func testConfidenceThresholdIsConfigurable() throws {
        let (run, reference) = try cleanRun()
        // Far-leg keypoints sit around 0.36–0.65 in the synthetic detector model.
        var strict = GaitConfiguration()
        strict.minimumCriticalKeypointConfidence = 0.8
        let analysis = analyze(run.track, like: run, configuration: strict)
        XCTAssertEqual(analysis.steps.count, reference.steps.count)
        for step in analysis.steps where !step.isNearSide { XCTAssertEqual(step.rejection, .lowKeypointConfidence) }
        XCTAssertTrue(analysis.steps.contains { $0.isNearSide && $0.isValid })
    }

    // MARK: Outside the central 70 % of the frame width

    /// "or the foot is outside the central 70 % of the frame width": with a 1920 px frame the band is 288…1632 px.
    func testFeetOutsideTheCentralSeventyPercentAreRejected() throws {
        let (run, reference) = try cleanRun()
        let width = run.track.imageSize.width
        XCTAssertEqual(width, 1920)
        XCTAssertTrue(reference.steps.allSatisfy { $0.rejection != .outsideCentralFrame }, "a centred treadmill runner is inside the band")
        // Shift the whole runner 38 % of the width to the right: the feet land beyond 85 % (1632 px).
        let shifted = run.track.translated(by: Vector2(x: 0.38 * width, y: 0))
        let analysis = analyze(shifted, like: run)
        XCTAssertEqual(analysis.steps.count, reference.steps.count)
        for step in analysis.steps {
            let foot = try XCTUnwrap(shifted.frames[step.initialContact.frameIndex].position(.ankle(step.side)))
            XCTAssertGreaterThan(foot.x, 0.85 * width)
            XCTAssertEqual(step.rejection, .outsideCentralFrame)
        }
        // And to the left.
        let left = analyze(run.track.translated(by: Vector2(x: -0.38 * width, y: 0)), like: run)
        XCTAssertTrue(left.steps.allSatisfy { $0.rejection == .outsideCentralFrame })
        XCTAssertTrue(left.validSteps.isEmpty)
    }

    func testOutdoorStepsAreRejectedExactlyWhereTheFootIsOutsideTheBand() throws {
        let run = try SyntheticClips.outdoor(fps: 120)
        let analysis = SyntheticClips.analyze(run)
        let width = run.track.imageSize.width
        var outside = 0
        for step in analysis.steps {
            var positions = [try XCTUnwrap(run.track.frames[step.initialContact.frameIndex].position(.ankle(step.side))).x]
            if let toeOff = step.toeOff { positions.append(try XCTUnwrap(run.track.frames[toeOff.frameIndex].position(.ankle(step.side))).x) }
            let isOutside = positions.contains { $0 < 0.15 * width || $0 > 0.85 * width }
            if isOutside { outside += 1 }
            XCTAssertEqual(step.rejection == .outsideCentralFrame, isOutside, "step \(step.index)")
        }
        XCTAssertGreaterThanOrEqual(outside, 2, "a pass crosses the whole frame, so its first and last contacts are near the edges")
        XCTAssertGreaterThanOrEqual(analysis.validSteps.count, 8)
    }

    func testCentralBandWidthIsConfigurable() throws {
        let run = try SyntheticClips.outdoor(fps: 120)
        var whole = GaitConfiguration()
        whole.centralFrameWidthFraction = 1
        XCTAssertFalse(SyntheticClips.analyze(run, configuration: whole).steps.contains { $0.rejection == .outsideCentralFrame })
        var narrow = GaitConfiguration()
        narrow.centralFrameWidthFraction = 0.3
        let narrowCount = SyntheticClips.analyze(run, configuration: narrow).steps.filter { $0.rejection == .outsideCentralFrame }.count
        let defaultCount = SyntheticClips.analyze(run).steps.filter { $0.rejection == .outsideCentralFrame }.count
        XCTAssertGreaterThan(narrowCount, defaultCount)
    }

    // MARK: Bone-length-rejected critical frames

    /// A critical frame that failed the bone-length check (§4.6.6) cannot be measured: the step is rejected.
    func testBoneLengthRejectedContactFrameRejectsTheStep() throws {
        let (run, reference) = try cleanRun()
        let target = try XCTUnwrap(reference.steps.first { $0.isNearSide && $0.isValid && $0.index > 2 })
        let frameIndex = target.initialContact.frameIndex
        // Move the knee 30 % of a thigh along the thigh: thigh and shank lengths are both off by far more than 12 %.
        let track = run.track.editingFrame(frameIndex) { frame in
            guard let hip = frame.position(.hip(target.side)), let knee = frame.position(.knee(target.side)) else { return }
            let moved = knee + (knee - hip) * 0.3
            frame.joints[.knee(target.side)] = Keypoint(x: moved.x, y: moved.y, confidence: 0.9)
        }
        let analysis = analyze(track, like: run)
        XCTAssertEqual(analysis.rejectedFrameIndices, [frameIndex])
        XCTAssertEqual(analysis.steps[target.index].initialContact.frameIndex, frameIndex)
        XCTAssertEqual(analysis.steps[target.index].rejection, .boneLengthInconsistent)
        XCTAssertEqual(analysis.steps.filter { $0.rejection == .boneLengthInconsistent }.count, 1)
    }

    func testBoneLengthRejectedToeOffFrameRejectsTheStep() throws {
        let (run, reference) = try cleanRun()
        let target = try XCTUnwrap(reference.steps.first { $0.isValid && $0.index > 2 })
        let frameIndex = try XCTUnwrap(target.toeOff).frameIndex
        // The OTHER leg's knee: the frame as a whole is rejected, whichever segment was inconsistent.
        let other = target.side.opposite
        let track = run.track.editingFrame(frameIndex) { $0.joints[.knee(other)]?.y += 70 }
        let analysis = analyze(track, like: run)
        XCTAssertEqual(analysis.rejectedFrameIndices, [frameIndex])
        XCTAssertEqual(analysis.steps[target.index].rejection, .boneLengthInconsistent)
    }

    // MARK: No toe-off

    func testAContactWithNoToeOffInViewIsAnIncompleteStance() throws {
        let (run, reference) = try cleanRun()
        let target = try XCTUnwrap(reference.steps.first { $0.isValid && $0.index > 4 })
        // Cut the clip 120 ms after that contact: the foot is still on the ground.
        let track = run.track.truncated(after: target.initialContact.time + 0.12)
        let analysis = analyze(track, like: run)
        let last = try XCTUnwrap(analysis.steps.last)
        XCTAssertEqual(last.initialContact.time, target.initialContact.time, accuracy: 0.004)
        XCTAssertNil(last.toeOff)
        XCTAssertNil(last.contactTime)
        XCTAssertEqual(last.rejection, .incompleteStance)
        XCTAssertFalse(analysis.events.contains { $0.kind == .toeOff && $0.time > last.initialContact.time })
    }

    // MARK: Implausible timing

    /// The same poses played 2.6× slower: every contact lasts about 650 ms, beyond any running contact time.
    func testContactTimeBeyondThePlausibleMaximumIsImplausibleTiming() throws {
        let (run, reference) = try cleanRun()
        let slow = run.track.slowedDown(by: 2.6)
        var capture = run.capture
        capture.nominalFPS = slow.nominalFPS
        capture.treadmillBeltSpeedMetersPerSecond = nil          // read the belt off the feet
        let analysis = GaitAnalyzer().analyze(GaitInput(track: slow, capture: capture, profile: run.profile))
        XCTAssertGreaterThanOrEqual(analysis.steps.count, reference.steps.count - 2)
        let paired = analysis.steps.filter { $0.toeOff != nil }
        XCTAssertFalse(paired.isEmpty)
        for step in paired {
            XCTAssertGreaterThan(try XCTUnwrap(step.contactTime), GaitConfiguration().maximumContactSeconds)
            XCTAssertEqual(step.rejection, .implausibleTiming)
        }
        XCTAssertTrue(analysis.validSteps.isEmpty)
    }

    func testStepTimeOutsideThePlausibleRangeIsImplausibleTiming() throws {
        let (run, reference) = try cleanRun()
        // A plausibility window that excludes this runner's 353 ms steps.
        var configuration = GaitConfiguration()
        configuration.maximumStepSeconds = 0.3
        let tooLong = analyze(run.track, like: run, configuration: configuration)
        XCTAssertTrue(tooLong.steps.filter { $0.stepTime != nil }.allSatisfy { $0.rejection == .implausibleTiming })
        configuration = GaitConfiguration()
        configuration.minimumStepSeconds = 0.4
        let tooShort = analyze(run.track, like: run, configuration: configuration)
        XCTAssertTrue(tooShort.steps.filter { $0.stepTime != nil }.allSatisfy { $0.rejection == .implausibleTiming })
        XCTAssertEqual(tooShort.steps.count, reference.steps.count)
    }

    // MARK: StepBuilder directly

    func testRulesAreAppliedInSpecOrderAndLinksStayInsideAPass() {
        let builder = StepBuilder(configuration: GaitConfiguration())
        func event(_ kind: GaitEventKind, _ side: BodySide, _ time: Double, frame: Int, confidence: Double = 0.9) -> GaitEvent {
            GaitEvent(kind: kind, side: side, frameIndex: frame, time: time, keypointConfidence: confidence)
        }
        func contact(pass: Int, _ side: BodySide, at time: Double, frame: Int, toeOffFrame: Int? = nil, confidence: Double = 0.9) -> FootContact {
            FootContact(passIndex: pass, side: side, initialContact: event(.initialContact, side, time, frame: frame, confidence: confidence),
                        toeOff: toeOffFrame.map { event(.toeOff, side, time + 0.25, frame: $0) },
                        contactJoint: .ankle(side), toeOffJoint: toeOffFrame == nil ? nil : .ankle(side))
        }
        // Ten frames; ankles at x = 960 except frame 9 (x = 100, outside the band).
        let frames: [PoseFrame] = (0..<10).map { index in
            let x = index == 9 ? 100.0 : 960.0
            return PoseFrame(index: index, timestamp: Double(index) * 0.1, joints: [
                .leftAnkle: Keypoint(x: x, y: 900, confidence: 0.9), .rightAnkle: Keypoint(x: x, y: 900, confidence: 0.9),
            ])
        }
        let passes = [RunPass(index: 0, firstFrameIndex: 0, lastFrameIndex: 4, direction: .leftToRight, nearSide: .right),
                      RunPass(index: 1, firstFrameIndex: 5, lastFrameIndex: 9, direction: .rightToLeft, nearSide: .left)]
        let contacts = [
            contact(pass: 0, .right, at: 0.00, frame: 0, toeOffFrame: 2),
            contact(pass: 0, .left, at: 0.35, frame: 3, toeOffFrame: 4),
            contact(pass: 0, .right, at: 0.70, frame: 4),                                   // no toe-off
            contact(pass: 1, .left, at: 5.00, frame: 5, toeOffFrame: 6, confidence: 0.2),   // low confidence AND frame 5 rejected
            contact(pass: 1, .right, at: 5.35, frame: 9, toeOffFrame: 9),                   // outside the band AND frame 9 rejected
            contact(pass: 1, .left, at: 5.70, frame: 7, toeOffFrame: 8),
        ]
        let steps = builder.steps(contacts: contacts.shuffledDeterministically(), passes: passes, frames: frames, rejectedFrames: [5, 8, 9], imageWidth: 1920)
        XCTAssertEqual(steps.map(\.index), Array(0..<6))
        XCTAssertEqual(steps.map(\.passIndex), [0, 0, 0, 1, 1, 1])
        XCTAssertEqual(steps.map(\.isNearSide), [true, false, true, true, false, true])
        // Links: next contact of the other foot and of the same foot, never across the pass boundary.
        XCTAssertEqual(steps[0].nextContralateralContact?.time, 0.35)
        XCTAssertEqual(steps[0].nextIpsilateralContact?.time, 0.70)
        XCTAssertEqual(steps[1].nextContralateralContact?.time, 0.70)
        XCTAssertNil(steps[1].nextIpsilateralContact)
        XCTAssertNil(steps[2].nextContralateralContact, "the next contact is in another pass")
        XCTAssertNil(steps[2].nextIpsilateralContact)
        XCTAssertEqual(steps[3].nextContralateralContact?.time, 5.35)
        XCTAssertEqual(steps[3].nextIpsilateralContact?.time, 5.70)
        // Rejections, first applicable rule in spec order.
        XCTAssertNil(steps[0].rejection)
        XCTAssertNil(steps[1].rejection)
        XCTAssertEqual(steps[2].rejection, .incompleteStance)
        XCTAssertEqual(steps[3].rejection, .lowKeypointConfidence, "confidence is checked before the bone-length rule")
        XCTAssertEqual(steps[4].rejection, .outsideCentralFrame, "the frame band is checked before the bone-length rule")
        XCTAssertEqual(steps[5].rejection, .boneLengthInconsistent, "its toe-off frame (8) failed the bone-length check")
    }

    func testAMissedContralateralContactLeavesTheStepOpenRatherThanDoublingItsLength() {
        let builder = StepBuilder(configuration: GaitConfiguration())
        func contact(_ side: BodySide, at time: Double) -> FootContact {
            FootContact(passIndex: 0, side: side,
                        initialContact: GaitEvent(kind: .initialContact, side: side, frameIndex: 0, time: time, keypointConfidence: 0.9),
                        toeOff: GaitEvent(kind: .toeOff, side: side, frameIndex: 0, time: time + 0.25, keypointConfidence: 0.9),
                        contactJoint: .ankle(side), toeOffJoint: .ankle(side))
        }
        // right, (left missed), right, left
        let steps = builder.steps(contacts: [contact(.right, at: 0), contact(.right, at: 0.7), contact(.left, at: 1.05)],
                                  passes: [RunPass(index: 0, firstFrameIndex: 0, lastFrameIndex: 0, direction: .leftToRight, nearSide: .right)],
                                  frames: [PoseFrame(index: 0, timestamp: 0, joints: [:])], rejectedFrames: [], imageWidth: 1920)
        XCTAssertNil(steps[0].nextContralateralContact, "the left contact at 1.05 s closes the SECOND right step, not the first")
        XCTAssertNil(steps[0].stepTime)
        XCTAssertEqual(steps[0].strideTime ?? 0, 0.7, accuracy: 1e-12)
        XCTAssertEqual(steps[1].stepTime ?? 0, 0.35, accuracy: 1e-12)
    }
}

private extension Array {
    /// A fixed permutation (reverse, then swap neighbours): the builder must not depend on input order.
    func shuffledDeterministically() -> [Element] {
        var result = Array(reversed())
        var index = 0
        while index + 1 < result.count {
            result.swapAt(index, index + 1)
            index += 2
        }
        return result
    }
}
