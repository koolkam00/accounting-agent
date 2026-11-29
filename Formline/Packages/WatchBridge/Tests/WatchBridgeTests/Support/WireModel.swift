import Core
import Foundation
import WatchBridge

/// The version-1 wire form, written down a second time by hand from its documentation:
///
/// ```
/// {"schemaVersion":1,"id":"<UUID>","sentAt":<seconds since 2001-01-01Z>,"message":{"kind":…}}
/// ```
///
/// Every token is spelled out here rather than taken from a raw value, and every switch is exhaustive, so a new
/// case or a renamed token cannot slip onto the wire without this file being touched.
enum WireModel {
    static func tree(for envelope: WatchEnvelope) -> WireTree {
        .object([
            "schemaVersion": .number(Double(envelope.schemaVersion)),
            "id": .string(envelope.id.uuidString),
            "sentAt": .number(envelope.sentAt.timeIntervalSinceReferenceDate),
            "message": tree(for: envelope.message),
        ])
    }

    static func tree(for message: WatchMessage) -> WireTree {
        switch message {
        case .remoteCommand(let command):
            return .object(["kind": .string("remoteCommand"), "command": .string(token(command))])
        case .captureState(let state):
            let readiness: WireTree = .object([
                "isReady": .bool(state.readiness.isReady),
                "passedCheckCount": .number(Double(state.readiness.passedCheckCount)),
                "totalCheckCount": .number(Double(state.readiness.totalCheckCount)),
                "blockingCheckIDs": .list(state.readiness.blockingCheckIDs.map { .string($0) }),
            ])
            return .object(["kind": .string("captureState"),
                            "state": .object(["phase": .string(token(state.phase)), "readiness": readiness])])
        case .checkpoint(let checkpoint):
            return .object(["kind": .string("checkpoint"), "checkpoint": .string(token(checkpoint))])
        case .liveForm(let sample):
            var values: [String: WireTree] = [:]
            if let value = sample.cadenceStepsPerMinute { values["cadenceStepsPerMinute"] = .number(value) }
            if let value = sample.groundContactTimeMilliseconds { values["groundContactTimeMilliseconds"] = .number(value) }
            if let value = sample.verticalOscillationCentimeters { values["verticalOscillationCentimeters"] = .number(value) }
            return .object(["kind": .string("liveForm"), "sample": .object(values)])
        }
    }

    static func token(_ command: WatchRemoteCommand) -> String {
        switch command {
        case .arm: "arm"
        case .start: "start"
        case .stop: "stop"
        case .cancel: "cancel"
        }
    }

    static func token(_ phase: WatchCapturePhase) -> String {
        switch phase {
        case .inactive: "inactive"
        case .setup: "setup"
        case .checking: "checking"
        case .calibrating: "calibrating"
        case .armed: "armed"
        case .recording: "recording"
        case .reviewing: "reviewing"
        case .cancelled: "cancelled"
        case .failed: "failed"
        }
    }

    static func token(_ checkpoint: WatchCheckpointKind) -> String {
        switch checkpoint {
        case .calibrationComplete: "calibrationComplete"
        case .armed: "armed"
        case .recordingStarted: "recordingStarted"
        case .recordingStopped: "recordingStopped"
        case .captureCancelled: "captureCancelled"
        case .analysisFinished: "analysisFinished"
        case .formCheck: "formCheck"
        }
    }

    // MARK: What the layout says about each key

    /// Keys a reader does without: a missing reading, and a summary with no list of blocking checks.
    static func isOptional(_ path: [String]) -> Bool {
        if path == ["message", "state", "readiness", "blockingCheckIDs"] { return true }
        return path.count == 3 && path[0] == "message" && path[1] == "sample"
    }

    /// Paths whose string is one of a fixed set of tokens.
    static func isToken(_ path: [String]) -> Bool {
        [["message", "kind"], ["message", "command"], ["message", "checkpoint"], ["message", "state", "phase"]].contains(path)
    }

    static func dotted(_ path: [String]) -> String {
        path.joined(separator: ".")
    }

    /// The envelope a reader should give once the optional value at `path` is gone.
    static func envelope(_ envelope: WatchEnvelope, withoutOptionalAt path: [String]) -> WatchEnvelope {
        let message: WatchMessage
        switch envelope.message {
        case .captureState(let state):
            let readiness = WatchReadinessSummary(isReady: state.readiness.isReady, passedCheckCount: state.readiness.passedCheckCount,
                                                  totalCheckCount: state.readiness.totalCheckCount, blockingCheckIDs: [])
            message = .captureState(WatchCaptureState(phase: state.phase, readiness: readiness))
        case .liveForm(let sample):
            let key = path.last ?? ""
            message = .liveForm(LiveFormSample(
                cadenceStepsPerMinute: key == "cadenceStepsPerMinute" ? nil : sample.cadenceStepsPerMinute,
                groundContactTimeMilliseconds: key == "groundContactTimeMilliseconds" ? nil : sample.groundContactTimeMilliseconds,
                verticalOscillationCentimeters: key == "verticalOscillationCentimeters" ? nil : sample.verticalOscillationCentimeters))
        case .remoteCommand, .checkpoint:
            message = envelope.message
        }
        return WatchEnvelope(id: envelope.id, sentAt: envelope.sentAt, message: message)
    }

    // MARK: A seeded population

    /// `count` envelopes drawn from a seeded generator: every kind, every token, awkward numbers, summaries that
    /// need repair, and identifiers with characters that must be escaped. The same seed gives the same list.
    static func population(count: Int, seed: UInt64) -> [WatchEnvelope] {
        var generator = SeededGenerator(seed: seed)
        return (0..<count).map { _ in randomEnvelope(using: &generator) }
    }

    private static func randomEnvelope(using generator: inout SeededGenerator) -> WatchEnvelope {
        let high = UInt64.random(in: .min ... .max, using: &generator)
        let low = UInt64.random(in: .min ... .max, using: &generator)
        var bytes: [UInt8] = []
        for shift in stride(from: 56, through: 0, by: -8) { bytes.append(UInt8((high >> UInt64(shift)) & 0xFF)) }
        for shift in stride(from: 56, through: 0, by: -8) { bytes.append(UInt8((low >> UInt64(shift)) & 0xFF)) }
        let id = UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                             bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
        let seconds: Double = Bool.random(using: &generator)
            ? Double.random(in: 0..<1_000_000_000, using: &generator)
            : Double(Int.random(in: -1_000_000...1_000_000_000, using: &generator))
        return WatchEnvelope(id: id, sentAt: Date(timeIntervalSinceReferenceDate: seconds), message: randomMessage(using: &generator))
    }

    private static func randomMessage(using generator: inout SeededGenerator) -> WatchMessage {
        switch Int.random(in: 0..<4, using: &generator) {
        case 0:
            return .remoteCommand(WatchRemoteCommand.allCases.randomElement(using: &generator) ?? .arm)
        case 1:
            let identifiers: [String] = (0..<Int.random(in: 0...10, using: &generator)).map { _ in randomIdentifier(using: &generator) }
            let readiness = WatchReadinessSummary(isReady: Bool.random(using: &generator),
                                                  passedCheckCount: Int.random(in: -2...16, using: &generator),
                                                  totalCheckCount: Int.random(in: -2...16, using: &generator),
                                                  blockingCheckIDs: identifiers)
            return .captureState(WatchCaptureState(phase: WatchCapturePhase.allCases.randomElement(using: &generator) ?? .inactive,
                                                   readiness: readiness))
        case 2:
            return .checkpoint(WatchCheckpointKind.allCases.randomElement(using: &generator) ?? .armed)
        default:
            return .liveForm(LiveFormSample(cadenceStepsPerMinute: randomReading(using: &generator),
                                            groundContactTimeMilliseconds: randomReading(using: &generator),
                                            verticalOscillationCentimeters: randomReading(using: &generator)))
        }
    }

    private static func randomReading(using generator: inout SeededGenerator) -> Double? {
        switch Int.random(in: 0..<6, using: &generator) {
        case 0: return nil
        case 1: return Double(Int.random(in: 0...400, using: &generator))
        case 2: return Double.random(in: 0..<1, using: &generator)
        case 3: return Double.random(in: 0..<400, using: &generator)
        case 4: return Double.random(in: 0..<1, using: &generator) * 1e-9
        default: return Double.random(in: 1..<10, using: &generator) * 1e12
        }
    }

    private static func randomIdentifier(using generator: inout SeededGenerator) -> String {
        let alphabet: [String] = ["a", "b", "z", "A", "Q", "0", "9", "_", "-", ".", " ", "\"", "\\", "/", "\n", "\t", "\u{1}", "é", "ß", "走", "🏃"]
        let length = Int.random(in: 0...70, using: &generator)
        return (0..<length).map { _ in alphabet.randomElement(using: &generator) ?? "a" }.joined()
    }
}
