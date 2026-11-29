import Core
import XCTest
@testable import CaptureKit

/// Task rule: "pure choice among `CaptureFormatDescriptor`s: highest frame rate first — 240, then 120, then 60 —
/// at ≥ 1080p when possible, never one that needs audio".
final class FormatSelectorTests: XCTestCase {
    private let selector = FormatSelector()

    private func format(_ id: Int, _ width: Int, _ height: Int, max: Double, min: Double = 1, audio: Bool = false, binned: Bool = false,
                        hdr: Bool = false, view: Double? = nil) -> CaptureFormatDescriptor {
        CaptureFormatDescriptor(id: id, width: width, height: height, minFrameRate: min, maxFrameRate: max, requiresAudio: audio,
                                isBinned: binned, isHighDynamicRange: hdr, fieldOfViewDegrees: view)
    }

    func testNamedConstants() {
        XCTAssertEqual(FormatSelector.preferredFrameRates, [240, 120, 60])
        XCTAssertEqual(FormatSelector.fullResolutionShortSide, 1080)
        XCTAssertEqual(FormatSelector.minimumShortSide, 720)
    }

    /// A typical recent iPhone: 4K at 60 and 120, 1080p at up to 240, 720p at 240.
    func testPicks1080pAt240WhenThePhoneOffersIt() throws {
        let formats = [format(0, 1280, 720, max: 240), format(1, 1920, 1080, max: 60), format(2, 1920, 1080, max: 240),
                       format(3, 3840, 2160, max: 120), format(4, 3840, 2160, max: 60)]
        let selection = try XCTUnwrap(selector.select(from: formats))
        XCTAssertEqual(selection.format.id, 2)
        XCTAssertEqual(selection.frameRate, 240)
        XCTAssertEqual(selection.tier, .fps240)
    }

    func testFallsToOneTwentyThenSixty() throws {
        let noHighSpeed = [format(0, 1920, 1080, max: 120), format(1, 1920, 1080, max: 60), format(2, 3840, 2160, max: 60)]
        XCTAssertEqual(try XCTUnwrap(selector.select(from: noHighSpeed)).frameRate, 120)
        XCTAssertEqual(try XCTUnwrap(selector.select(from: noHighSpeed)).format.id, 0)
        let sixtyOnly = [format(0, 1920, 1080, max: 30), format(1, 1920, 1080, max: 60)]
        let selection = try XCTUnwrap(selector.select(from: sixtyOnly))
        XCTAssertEqual(selection.format.id, 1)
        XCTAssertEqual(selection.frameRate, 60)
        XCTAssertEqual(selection.tier, .fps60)
    }

    /// "Highest frame rate first": 240 at 720p beats 120 at 1080p.
    func testFrameRateOutranksResolution() throws {
        let formats = [format(0, 1920, 1080, max: 120), format(1, 1280, 720, max: 240)]
        let selection = try XCTUnwrap(selector.select(from: formats))
        XCTAssertEqual(selection.format.id, 1)
        XCTAssertEqual(selection.frameRate, 240)
    }

    /// "At ≥ 1080p when possible": within the chosen frame rate, 1080p beats 720p.
    func testWithinATierFullResolutionWins() throws {
        let formats = [format(0, 1280, 720, max: 240), format(1, 1920, 1080, max: 240)]
        XCTAssertEqual(try XCTUnwrap(selector.select(from: formats)).format.id, 1)
        // And 1080p beats 4K: more pixels than needed only cost time and space.
        let withFourK = [format(0, 3840, 2160, max: 120), format(1, 1920, 1080, max: 120), format(2, 1920, 1440, max: 120)]
        XCTAssertEqual(try XCTUnwrap(selector.select(from: withFourK)).format.id, 1)
        // Below 1080p, the bigger of the small ones.
        let small = [format(0, 1280, 720, max: 240), format(1, 1440, 810, max: 240)]
        XCTAssertEqual(try XCTUnwrap(selector.select(from: small)).format.id, 1)
    }

    /// "Never one that needs audio".
    func testNeverPicksAFormatThatNeedsAudio() throws {
        let formats = [format(0, 1920, 1080, max: 240, audio: true), format(1, 1920, 1080, max: 120)]
        let selection = try XCTUnwrap(selector.select(from: formats))
        XCTAssertEqual(selection.format.id, 1)
        XCTAssertFalse(selection.format.requiresAudio)
        XCTAssertNil(selector.select(from: [format(0, 1920, 1080, max: 240, audio: true)]), "nothing usable is better than sound capture")
    }

    func testNothingSmallerThan720pIsEverChosen() {
        XCTAssertNil(selector.select(from: [format(0, 640, 480, max: 240), format(1, 960, 540, max: 120)]))
        XCTAssertNil(selector.select(from: []))
    }

    func testTieBreakersPreferUnbinnedThenStandardRangeThenWiderViewThenListOrder() throws {
        let binned = [format(0, 1920, 1080, max: 240, binned: true), format(1, 1920, 1080, max: 240)]
        XCTAssertEqual(try XCTUnwrap(selector.select(from: binned)).format.id, 1)
        let hdr = [format(0, 1920, 1080, max: 120, hdr: true), format(1, 1920, 1080, max: 120)]
        XCTAssertEqual(try XCTUnwrap(selector.select(from: hdr)).format.id, 1)
        let views = [format(0, 1920, 1080, max: 120, view: 60), format(1, 1920, 1080, max: 120, view: 70)]
        XCTAssertEqual(try XCTUnwrap(selector.select(from: views)).format.id, 1)
        let same = [format(3, 1920, 1080, max: 120), format(1, 1920, 1080, max: 120)]
        XCTAssertEqual(try XCTUnwrap(selector.select(from: same)).format.id, 1)
    }

    func testNominalRatesAndMinimumRatesAreRespected() throws {
        // 239.76 counts as 240.
        XCTAssertEqual(try XCTUnwrap(selector.select(from: [format(0, 1920, 1080, max: 239.76)])).frameRate, 240)
        // A format that can only run at 240 cannot be used at 120 or 60, but is right for 240.
        XCTAssertTrue(format(0, 1920, 1080, max: 240, min: 240).supports(frameRate: 240))
        XCTAssertFalse(format(0, 1920, 1080, max: 240, min: 240).supports(frameRate: 120))
        XCTAssertFalse(format(0, 1920, 1080, max: 119, min: 1).supports(frameRate: 120))
    }

    /// Below 60 fps everywhere: the fastest format at its own top rate; the frame-rate live check then fails.
    func testBelowSixtyTakesTheFastestThereIs() throws {
        let slow = [format(0, 1920, 1080, max: 30), format(1, 3840, 2160, max: 30), format(2, 1920, 1080, max: 24)]
        let selection = try XCTUnwrap(selector.select(from: slow))
        XCTAssertEqual(selection.format.id, 0)
        XCTAssertEqual(selection.frameRate, 30)
        XCTAssertEqual(selection.tier, .below60)
        var input = LiveCheckInput.ideal()
        input.selectedFrameRate = selection.frameRate
        XCTAssertEqual(LiveCheckEvaluator().state(.frameRate, input), .fail)
    }

    func testPortraitDescriptorsAreJudgedByTheirShortSide() {
        XCTAssertEqual(format(0, 1080, 1920, max: 60).shortSide, 1080)
        XCTAssertEqual(format(0, 1920, 1080, max: 60).pixelCount, 2_073_600)
    }
}
