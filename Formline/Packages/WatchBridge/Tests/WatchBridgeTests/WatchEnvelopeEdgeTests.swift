import Core
import Foundation
import WatchBridge
import XCTest

/// Edges found in review: the size limit seen from the sender's side, the two zeros, and times that are not
/// finite. Each test states the rule it holds the package to.
final class WatchEnvelopeEdgeTests: XCTestCase {
    // MARK: Whatever is written can be read

    /// "Whatever the two encoders return, the matching decoder of the same build reads." The limit on what is
    /// read (`maximumEncodedBytes`) therefore also limits what is written: an envelope the other side would
    /// refuse for its size is refused before it is sent, with the same error.
    func testAnEnvelopeTooLargeToBeReadIsNotWritten() {
        // One "character" can be any number of bytes: a letter followed by combining marks is a single one,
        // so the limit of 64 characters per identifier does not bound the bytes.
        func identifier(marks: Int) -> String { "e" + String(repeating: "\u{0301}", count: marks) }
        XCTAssertEqual(identifier(marks: 40_000).count, 1)

        for marks in [10, 1_000, 20_000, 40_000, 200_000] {
            let summary = WatchReadinessSummary(isReady: false, passedCheckCount: 0, totalCheckCount: 1,
                                                blockingCheckIDs: [identifier(marks: marks)])
            XCTAssertEqual(summary.blockingCheckIDs, [identifier(marks: marks)], "one character is within the limit of 64")
            let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt,
                                         message: .captureState(WatchCaptureState(phase: .checking, readiness: summary)))
            switch Outcomes.encodingData(envelope) {
            case .success(let data):
                XCTAssertLessThanOrEqual(data.count, WatchEnvelope.maximumEncodedBytes)
                XCTAssertDecoded(Outcomes.decoding(data: data), envelope, "\(marks) marks: written, so it must be readable")
            case .failure(let error):
                guard case .payloadTooLarge(let bytes) = error else { return XCTFail("\(marks) marks: \(error)") }
                XCTAssertGreaterThan(bytes, WatchEnvelope.maximumEncodedBytes)
                XCTAssertGreaterThanOrEqual(marks, 20_000, "a small envelope must not be refused")
            }
            do throws(WatchCodingError) {
                let dictionary = try envelope.encodedPropertyList()
                XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary), envelope, "\(marks) marks: written, so it must be readable")
            } catch {
                guard case .payloadTooLarge(let bytes) = error else { return XCTFail("\(marks) marks: \(error)") }
                XCTAssertGreaterThan(bytes, WatchEnvelope.maximumEncodedBytes)
                XCTAssertGreaterThanOrEqual(marks, 20_000, "a small envelope must not be refused")
            }
        }

        // The largest of them really is over the limit, by either road.
        let huge = WatchReadinessSummary(isReady: false, passedCheckCount: 0, totalCheckCount: 1, blockingCheckIDs: [identifier(marks: 200_000)])
        let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .captureState(WatchCaptureState(phase: .checking, readiness: huge)))
        guard case .failure(.payloadTooLarge) = Outcomes.encodingData(envelope) else { return XCTFail("a 400 KB envelope was written") }
        XCTAssertThrowsError(try envelope.encodedPropertyList())
    }

    /// The same promise over the whole seeded population, and for the largest ordinary envelope there can be.
    func testEverythingWrittenIsReadBack() throws {
        let fullest = WatchReadinessSummary(isReady: false, passedCheckCount: Int.max, totalCheckCount: Int.max,
                                            blockingCheckIDs: Array(repeating: String(repeating: "\u{1}", count: 500), count: 50))
        let largest = WatchEnvelope(id: Fixtures.id, sentAt: Date(timeIntervalSinceReferenceDate: -Double.greatestFiniteMagnitude),
                                    message: .captureState(WatchCaptureState(phase: .calibrating, readiness: fullest)))
        XCTAssertLessThan(try largest.encodedData().count, 8192, "8 identifiers of 64 characters, each written as a 6-byte escape")
        for envelope in [largest] + WireModel.population(count: 300, seed: 0xED6E) {
            XCTAssertEqual(try WatchEnvelope.decode(data: envelope.encodedData()), envelope)
            XCTAssertEqual(try WatchEnvelope.decode(propertyList: envelope.encodedPropertyList()), envelope)
        }
    }

    // MARK: Equal envelopes give identical bytes

    /// "Equal envelopes give identical bytes." Zero and negative zero are equal numbers, so they must be
    /// written alike, and a reading of zero must never show up with a minus sign.
    func testTheTwoZerosAreOneValueOnTheWire() throws {
        let plain = LiveFormSample(cadenceStepsPerMinute: 0, groundContactTimeMilliseconds: 0, verticalOscillationCentimeters: 0)
        let signed = LiveFormSample(cadenceStepsPerMinute: -0.0, groundContactTimeMilliseconds: -0.0, verticalOscillationCentimeters: -0.0)
        XCTAssertEqual(plain, signed)
        for metric in LiveFormSample.metrics {
            XCTAssertEqual(signed.value(for: metric)?.sign, .plus, metric.rawValue)
        }
        let first = WatchEnvelope(id: Fixtures.id, sentAt: Date(timeIntervalSinceReferenceDate: 0), message: .liveForm(plain))
        let second = WatchEnvelope(id: Fixtures.id, sentAt: Date(timeIntervalSinceReferenceDate: -0.0), message: .liveForm(signed))
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.hashValue, second.hashValue)
        XCTAssertEqual(try first.encodedData(), try second.encodedData())
        let written = String(decoding: try second.encodedData(), as: UTF8.self)
        XCTAssertNil(written.range(of: ":-"), "no value is written with a minus sign: \(written)")
        XCTAssertTrue(written.hasSuffix(#""sentAt":0}"#), written)
        let dictionary = try second.encodedPropertyList()
        XCTAssertEqual((dictionary["sentAt"] as? Double)?.sign, .plus)

        // A negative zero that arrives is the same reading, and is passed on as plain zero.
        let arriving = WireModel.tree(for: first).text()
            .replacingOccurrences(of: #""cadenceStepsPerMinute":0"#, with: #""cadenceStepsPerMinute":-0.0"#)
            .replacingOccurrences(of: #""sentAt":0"#, with: #""sentAt":-0.0"#)
        XCTAssertEqual(arriving.components(separatedBy: "-0.0").count, 3, "the payload under test carries two negative zeros: \(arriving)")
        let decoded = try WatchEnvelope.decode(data: Data(arriving.utf8))
        XCTAssertEqual(decoded, first)
        XCTAssertEqual(try decoded.encodedData(), try first.encodedData())
    }

    // MARK: Freshness

    /// "An envelope is fresh when the receiver's clock and the envelope's `sentAt` differ by no more than the
    /// lifetime of its kind, in either direction." Restated as a window around `sentAt` and compared over a
    /// seeded spread of kinds, lifetimes and clock differences (quarter seconds, so every sum is exact).
    func testFreshnessIsAWindowAroundTheSendTime() {
        var generator = SeededGenerator(seed: 0xF2E5)
        var fresh = 0
        var stale = 0
        for _ in 0..<4000 {
            let lifetimes = (0..<3).map { _ in Double(Int.random(in: 0...240, using: &generator)) / 4 }
            let policy = WatchFreshnessPolicy(remoteCommandLifetime: lifetimes[0], checkpointLifetime: lifetimes[1], liveFormLifetime: lifetimes[2])
            let message = Fixtures.oneOfEachKind[Int.random(in: 0..<Fixtures.oneOfEachKind.count, using: &generator)]
            let difference = Double(Int.random(in: -480...480, using: &generator)) / 4
            let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: message)
            let now = Fixtures.sentAt.addingTimeInterval(difference)

            let expected: Bool
            switch message {
            case .captureState: expected = true
            case .remoteCommand: expected = now >= Fixtures.sentAt.addingTimeInterval(-lifetimes[0]) && now <= Fixtures.sentAt.addingTimeInterval(lifetimes[0])
            case .checkpoint: expected = now >= Fixtures.sentAt.addingTimeInterval(-lifetimes[1]) && now <= Fixtures.sentAt.addingTimeInterval(lifetimes[1])
            case .liveForm: expected = now >= Fixtures.sentAt.addingTimeInterval(-lifetimes[2]) && now <= Fixtures.sentAt.addingTimeInterval(lifetimes[2])
            }
            XCTAssertEqual(policy.isFresh(envelope, at: now), expected, "\(message.kind) sent \(difference) s ago, lifetimes \(lifetimes)")
            if expected { fresh += 1 } else { stale += 1 }
        }
        XCTAssertGreaterThan(fresh, 500)
        XCTAssertGreaterThan(stale, 500)
    }

    /// "A late `start` must not begin a recording": once a command has expired it never becomes fresh again as
    /// the receiver's clock moves on.
    func testAnExpiredCommandStaysExpired() {
        let policy = WatchFreshnessPolicy()
        let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .remoteCommand(.start))
        var expired = false
        for step in 0...2000 {
            let isFresh = policy.isFresh(envelope, at: Fixtures.sentAt.addingTimeInterval(Double(step) * 0.125))
            if expired { XCTAssertFalse(isFresh, "fresh again \(Double(step) * 0.125) s after sending") }
            if !isFresh { expired = true }
        }
        XCTAssertTrue(expired)
    }

    /// An envelope whose time cannot be judged is never fresh, even under a lifetime without end.
    func testATimeThatIsNotFiniteIsNeverFreshWhateverTheLifetime() {
        let patient = WatchFreshnessPolicy(remoteCommandLifetime: .infinity, checkpointLifetime: .infinity, liveFormLifetime: .infinity)
        let now = Fixtures.sentAt
        XCTAssertTrue(patient.isFresh(WatchEnvelope(id: Fixtures.id, sentAt: Date(timeIntervalSinceReferenceDate: 0), message: .remoteCommand(.start)), at: now),
                      "a lifetime without end keeps any real time fresh")
        for seconds in [Double.infinity, -.infinity, .nan] {
            let sentAt = Date(timeIntervalSinceReferenceDate: seconds)
            for message in [WatchMessage.remoteCommand(.start), .checkpoint(.armed), .liveForm(.empty)] {
                let envelope = WatchEnvelope(id: Fixtures.id, sentAt: sentAt, message: message)
                XCTAssertFalse(patient.isFresh(envelope, at: now), "\(message.kind) sent at \(seconds)")
                XCTAssertFalse(patient.isFresh(WatchEnvelope(id: Fixtures.id, sentAt: now, message: message), at: sentAt), "\(message.kind) read at \(seconds)")
                XCTAssertFalse(WatchFreshnessPolicy().isFresh(envelope, at: now))
            }
        }
    }
}
