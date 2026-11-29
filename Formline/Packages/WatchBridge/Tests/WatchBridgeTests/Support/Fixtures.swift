import Core
import Foundation
import WatchBridge

/// Fixed values for tests: no wall clock, no random identifiers.
enum Fixtures {
    /// 2023-03-08T20:26:40.5Z as seconds since the reference date. Half a second, so the wire shows a fraction.
    static let sentAt = Date(timeIntervalSinceReferenceDate: 700_000_000.5)

    /// "11111111-2222-3333-4444-555555555555"
    static let id = UUID(uuid: (0x11, 0x11, 0x11, 0x11, 0x22, 0x22, 0x33, 0x33, 0x44, 0x44, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55))
    static let idText = "11111111-2222-3333-4444-555555555555"

    /// A different identifier for every `number` from 0 to 65 535.
    static func uuid(_ number: Int) -> UUID {
        UUID(uuid: (0xF0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, UInt8((number >> 8) & 0xFF), UInt8(number & 0xFF)))
    }

    static let readinessSamples: [WatchReadinessSummary] = [
        .noChecks,
        WatchReadinessSummary(isReady: true, passedCheckCount: 6, totalCheckCount: 6),
        WatchReadinessSummary(isReady: true, passedCheckCount: 5, totalCheckCount: 6),
        WatchReadinessSummary(isReady: false, passedCheckCount: 4, totalCheckCount: 6, blockingCheckIDs: ["level", "distance"]),
        WatchReadinessSummary(isReady: false, passedCheckCount: 0, totalCheckCount: 9,
                              blockingCheckIDs: ["a", "b", "c", "d", "e", "f", "g", "h"]),
    ]

    /// Every combination of present and missing values, plus values that are awkward to write as text.
    static let liveFormSamples: [LiveFormSample] = {
        var samples: [LiveFormSample] = []
        for cadence in [nil, 172.0] as [Double?] {
            for contact in [nil, 238.5] as [Double?] {
                for oscillation in [nil, 8.4] as [Double?] {
                    samples.append(LiveFormSample(cadenceStepsPerMinute: cadence, groundContactTimeMilliseconds: contact,
                                                  verticalOscillationCentimeters: oscillation))
                }
            }
        }
        samples.append(LiveFormSample(cadenceStepsPerMinute: 0, groundContactTimeMilliseconds: 0, verticalOscillationCentimeters: 0))
        samples.append(LiveFormSample(cadenceStepsPerMinute: 171.33333333333334, groundContactTimeMilliseconds: 0.1 + 0.2,
                                      verticalOscillationCentimeters: 1e-7))
        samples.append(LiveFormSample(cadenceStepsPerMinute: 123_456_789.125, groundContactTimeMilliseconds: 1.0 / 3.0,
                                      verticalOscillationCentimeters: 7.95))
        return samples
    }()

    /// Every message this build can say: each command, each phase with each readiness sample, each checkpoint,
    /// and each live form sample.
    static let everyMessage: [WatchMessage] = {
        var messages: [WatchMessage] = WatchRemoteCommand.allCases.map { .remoteCommand($0) }
        for phase in WatchCapturePhase.allCases {
            for readiness in readinessSamples {
                messages.append(.captureState(WatchCaptureState(phase: phase, readiness: readiness)))
            }
        }
        messages += WatchCheckpointKind.allCases.map { .checkpoint($0) }
        messages += liveFormSamples.map { .liveForm($0) }
        return messages
    }()

    /// One message of each kind, for tests that do not need all of them.
    static let oneOfEachKind: [WatchMessage] = [
        .remoteCommand(.start),
        .captureState(WatchCaptureState(phase: .armed, readiness: readinessSamples[3])),
        .checkpoint(.recordingStarted),
        .liveForm(LiveFormSample(cadenceStepsPerMinute: 172, groundContactTimeMilliseconds: 238.5, verticalOscillationCentimeters: 8.4)),
    ]

    static func envelope(_ message: WatchMessage, number: Int = 0, sentAt: Date = Fixtures.sentAt) -> WatchEnvelope {
        WatchEnvelope(id: uuid(number), sentAt: sentAt, message: message)
    }

    /// One envelope per message of `everyMessage`, each with its own identifier and send time.
    static let everyEnvelope: [WatchEnvelope] = everyMessage.enumerated().map { index, message in
        envelope(message, number: index, sentAt: sentAt.addingTimeInterval(Double(index) * 0.25))
    }

    /// `count` envelopes with distinct identifiers starting at `first`, cycling through one message of each kind.
    static func envelopes(count: Int, first: Int = 0) -> [WatchEnvelope] {
        (0..<count).map { offset in
            envelope(oneOfEachKind[offset % oneOfEachKind.count], number: first + offset,
                     sentAt: sentAt.addingTimeInterval(Double(offset)))
        }
    }

    /// A version-1 envelope as a dictionary, for tests that take one apart.
    static func dictionary(message: [String: Any] = ["kind": "remoteCommand", "command": "start"]) -> [String: Any] {
        ["schemaVersion": 1, "id": idText, "sentAt": 700_000_000.5, "message": message]
    }

    /// A version-1 envelope as JSON text around the given message object.
    static func json(message: String = #"{"command":"start","kind":"remoteCommand"}"#, schemaVersion: String = "1") -> String {
        #"{"id":"\#(idText)","message":\#(message),"schemaVersion":\#(schemaVersion),"sentAt":700000000.5}"#
    }
}
