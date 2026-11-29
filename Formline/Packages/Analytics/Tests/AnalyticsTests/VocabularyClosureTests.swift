import Analytics
import Core
import XCTest

/// The vocabulary looked at from the outside: by decoding everything that could be written, by counting, and
/// by reading the log the way the runner would. None of these go through `AnalyticsEvent.allCases` to find
/// the events; they use it only as the claim to be checked.
final class VocabularyClosureTests: XCTestCase {
    /// JSON literals tried in every payload position: every token of every payload type, both booleans, and
    /// the kinds of value an event must never hold (a measured number, a count, free text, a list, an object).
    private func literalPool() -> [String] {
        var tokens: [String] = CameraView.allCases.map(\.rawValue)
        tokens += CaptureEnvironment.allCases.map(\.rawValue)
        tokens += AnalysisDurationBucket.allCases.map(\.rawValue)
        tokens += RefusalReason.allCases.map(\.rawValue)
        tokens += MetricID.allCases.map(\.rawValue)
        tokens += AnalyticsPaywallTrigger.allCases.map(\.rawValue)
        tokens += ["", "S99", "172.5", "a runner wrote this", "app_opened", "SIDE"]
        return tokens.map { "\"\($0)\"" } + ["true", "false", "172.5", "6", "null", "[\"side\"]", "{\"view\":\"side\"}"]
    }

    /// Contract C3: "Events carry no free text, no metric values, no identifiers beyond an event name + small enums."
    ///
    /// Every name is paired with every literal in every payload position (and every second literal for the one
    /// event that has two payload values). Whatever decodes must say exactly what was written, and the events
    /// reached this way must be the whole of `allCases`: there is no event outside the list, and no listed
    /// event that cannot be written.
    func testDecodingEveryWritableLineReachesExactlyTheListedEvents() throws {
        let pool = literalPool()
        let decoder = JSONDecoder()
        var reached = Set<AnalyticsEvent>()
        var attempts = 0
        for name in ReferenceLog.names {
            for first in pool {
                for second in pool {
                    attempts += 1
                    let head: String = "{\"name\":\"\(name)\",\"view\":\(first),\"durationBucket\":\(first),\"reason\":\(first),"
                    let tail: String = "\"detailed\":\(first),\"metric\":\(first),\"comparable\":\(first),\"trigger\":\(first),\"environment\":\(second)}"
                    let text: String = head + tail
                    guard let event = try? decoder.decode(AnalyticsEvent.self, from: Data(text.utf8)) else { continue }
                    reached.insert(event)
                    for (key, literal) in ReferenceLog.fields(event) {
                        let written: String = key == "name" ? "\"\(name)\"" : (key == "environment" ? second : first)
                        if literal != written {
                            XCTFail("\(text) decoded to \(event), whose \(key) is \(literal)")
                        }
                    }
                }
            }
        }
        XCTAssertEqual(attempts, ReferenceLog.names.count * pool.count * pool.count)
        XCTAssertEqual(reached, Set(AnalyticsEvent.allCases))

        // The same number by arithmetic: 18 cases, 7 of them with a payload.
        let withoutPayload = 11
        var expected: Int = withoutPayload
        expected += CameraView.allCases.count * CaptureEnvironment.allCases.count
        expected += AnalysisDurationBucket.allCases.count + RefusalReason.allCases.count + MetricID.allCases.count
        expected += AnalyticsPaywallTrigger.allCases.count + 2 + 2
        XCTAssertEqual(reached.count, expected)
        XCTAssertEqual(AnalyticsEvent.allCases.count, expected)
        XCTAssertEqual(ReferenceLog.names.count, 18)
    }

    /// "small enums": the whole vocabulary stays small enough to read in full. A payload with a wide range
    /// (a fine-grained bucket, a number in disguise) would push it past this.
    func testTheWholeVocabularyStaysSmall() {
        XCTAssertLessThanOrEqual(AnalyticsEvent.allCases.count, 128)
        XCTAssertLessThanOrEqual(AnalysisDurationBucket.allCases.count, 8, "a bucket fine enough to stand in for the time itself")
    }

    /// Two different events never share a written form, and equal events always do.
    func testTheWrittenFormTellsEveryEventApart() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var byLine: [String: AnalyticsEvent] = [:]
        for event in AnalyticsEvent.allCases {
            let line = String(decoding: try encoder.encode(event), as: UTF8.self)
            XCTAssertNil(byLine.updateValue(event, forKey: line), "\(line) is written for two events")
            // "at" sorts before every other key, so the hand-built line minus its date-time is the event alone.
            let handBuilt = ReferenceLog.line(event, at: 0).replacingOccurrences(of: "\"at\":\"1970-01-01T00:00:00Z\",", with: "")
            XCTAssertEqual(line, handBuilt)
        }
        XCTAssertEqual(byLine.count, AnalyticsEvent.allCases.count)
        for (line, event) in byLine {
            XCTAssertEqual(try JSONDecoder().decode(AnalyticsEvent.self, from: Data(line.utf8)), event)
        }
    }

    /// No value in any line can be read as a measurement or as an identifier: nothing parses as a number or a
    /// UUID, nothing has spaces or separators, and digits appear only in catalogue keys of metrics ("S7") and
    /// in the labels of the duration buckets ("5to15s").
    func testNoWrittenValueLooksLikeAMeasurementOrAnIdentifier() throws {
        let catalogueKey = #"^[SRW][0-9]{1,2}(\.[A-Za-z][A-Za-z0-9]*)?$"#
        let bucketLabel = #"^(under[0-9]{1,3}s|[0-9]{1,3}to[0-9]{1,3}s|[0-9]{1,3}sOrMore)$"#
        for event in AnalyticsEvent.allCases {
            let text = String(decoding: try JSONEncoder().encode(event), as: UTF8.self)
            let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            XCTAssertLessThanOrEqual(object.count, 3, text)
            for (key, value) in object {
                guard let token = value as? String else {
                    // Not text: then it is one of the two flags, written as a bare `true` or `false`.
                    XCTAssertTrue(["detailed", "comparable"].contains(key), text)
                    XCTAssertTrue(text.contains("\"\(key)\":true") || text.contains("\"\(key)\":false"), text)
                    continue
                }
                XCTAssertFalse(token.isEmpty)
                XCTAssertLessThanOrEqual(token.count, 24, token)
                XCTAssertNil(Double(token), "\(token) reads as a number")
                XCTAssertNil(UUID(uuidString: token), "\(token) reads as an identifier")
                XCTAssertNotNil(token.range(of: #"^[A-Za-z0-9_.]+$"#, options: .regularExpression), token)
                if token.contains(where: \.isNumber) {
                    let pattern = key == "metric" ? catalogueKey : bucketLabel
                    XCTAssertTrue(["metric", "durationBucket"].contains(key), "\(key) holds digits: \(token)")
                    XCTAssertNotNil(token.range(of: pattern, options: .regularExpression), "\(key) holds \(token)")
                }
            }
        }
    }

    /// Contract A.11 copy rules, applied to the log exactly as the runner can read it: every line, with
    /// `snake_case` and `camelCase` tokens split into their words first so that a word inside a token is seen.
    func testTheLogAsTheRunnerReadsItPassesTheCopyLint() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let sink = Fixture.sink(at: temp.file("events.jsonl"), capacity: 1)
        sink.record(contentsOf: AnalyticsEvent.allCases)
        let text = try sink.storedText()
        XCTAssertEqual(text.split(separator: "\n").count, AnalyticsEvent.allCases.count)

        XCTAssertEqual(Self.words(in: "analysisRefused S7.ratio poorKeypointConfidence capture_gate_blocked"),
                       "analysis Refused S ratio poor Keypoint Confidence capture gate blocked")
        // Spelled in pieces so that this file itself holds none of the phrases the lint looks for.
        let hidden = "becauseOf" + "Injury" + "Risk"
        XCTAssertEqual(CopySafety.violations(in: hidden), [], "the lint alone does not see inside a token")
        XCTAssertEqual(CopySafety.violations(in: Self.words(in: hidden)), ["injury" + " " + "risk"], "split into words, it does")
        for line in text.split(separator: "\n") {
            XCTAssertEqual(CopySafety.violations(in: String(line)), [], String(line))
            XCTAssertEqual(CopySafety.violations(in: Self.words(in: String(line))), [], String(line))
        }
    }

    /// Letters only, with a space wherever a token changes from lower to upper case or holds anything else.
    private static func words(in text: String) -> String {
        var result = ""
        var previous: Character = " "
        for character in text {
            if !character.isLetter {
                result.append(" ")
            } else {
                if character.isUppercase, previous.isLowercase { result.append(" ") }
                result.append(character)
            }
            previous = character
        }
        return result.split(separator: " ").joined(separator: " ")
    }
}
