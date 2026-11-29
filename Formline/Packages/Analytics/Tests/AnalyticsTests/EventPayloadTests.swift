import Analytics
import Core
import XCTest

/// Walks an enum value with `Mirror` and sorts every payload value into "allowed" or "violation".
/// Allowed is a short list on purpose: a `Bool`, or an enum case that has no payload of its own.
/// Text, floating-point numbers, integers, optionals, structs (dates, identifiers, URLs), classes and
/// collections are all violations.
enum PayloadInspector {
    struct Report: Equatable {
        /// Type names of the allowed payload values, in the order found.
        var leafTypes: [String] = []
        var violations: [String] = []
    }

    static func inspect(_ event: Any) -> Report {
        var report = Report()
        let mirror = Mirror(reflecting: event)
        guard mirror.displayStyle == .enum else {
            report.violations.append("\(type(of: event)) is not an enum")
            return report
        }
        for child in mirror.children {
            walk(child.value, path: child.label ?? "?", into: &report)
        }
        return report
    }

    private static func walk(_ value: Any, path: String, into report: inout Report) {
        if value is Bool {
            report.leafTypes.append("Bool")
            return
        }
        if value is any StringProtocol || value is Character {
            report.violations.append("\(path): text (\(type(of: value)))")
            return
        }
        if value is any BinaryFloatingPoint {
            report.violations.append("\(path): floating-point number (\(type(of: value)))")
            return
        }
        if value is any BinaryInteger {
            report.violations.append("\(path): integer (\(type(of: value)))")
            return
        }
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .tuple:
            for (index, child) in mirror.children.enumerated() {
                walk(child.value, path: "\(path).\(child.label ?? String(index))", into: &report)
            }
        case .enum where mirror.children.isEmpty:
            report.leafTypes.append(String(describing: type(of: value)))
        case .enum:
            report.violations.append("\(path): enum \(type(of: value)) carries a payload of its own")
        default:
            report.violations.append("\(path): \(type(of: value)) is neither a Bool nor a plain enum case")
        }
    }
}

/// Reads the payload types an enum declares, straight from its source text.
enum DeclaredPayloads {
    struct Case: Equatable {
        let name: String
        let payloadTypes: [String]
    }

    struct ParseFailure: Error, Equatable {
        let line: String
    }

    /// The cases declared in the body of `enum <name>`; the body ends at the first line that is only `}`.
    static func cases(ofEnum name: String, in source: String) throws -> [Case] {
        let lines = source.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.contains("enum \(name)") }) else { throw ParseFailure(line: "enum \(name) not found") }
        var result: [Case] = []
        for line in lines[(start + 1)...] {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text == "}" { break }
            guard text.hasPrefix("case ") else { continue }
            guard let match = text.firstMatch(of: #/^case\s+([A-Za-z0-9_]+)(?:\((.*)\))?$/#) else { throw ParseFailure(line: text) }
            let types = (match.2.map(String.init) ?? "")
                .split(separator: ",")
                .map { element -> String in
                    let parts = element.split(separator: ":")
                    return (parts.last.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
                }
            result.append(Case(name: String(match.1), payloadTypes: types))
        }
        return result
    }
}

final class EventPayloadTests: XCTestCase {
    /// The only types an event may carry: "ONLY Core enums, Bool, or small bucketed enums defined here
    /// (never String, never numbers measured from the runner, never identifiers)".
    private let allowedPayloadTypes: Set<String> = [
        "Bool", "CameraView", "CaptureEnvironment", "RefusalReason", "MetricID",   // Bool and Core enums
        "AnalysisDurationBucket", "AnalyticsPaywallTrigger",                       // bucketed enums of this package
    ]

    /// Reflective proof over every event that can exist. `AnalyticsEventTests` proves that `allCases` covers
    /// every case and every payload value, and the compiler forces `kind` to list every case.
    func testNoEventCarriesTextOrAFloatingPointNumberOrAnyOtherOpenValue() {
        var seen = Set<String>()
        for event in AnalyticsEvent.allCases {
            let report = PayloadInspector.inspect(event)
            XCTAssertEqual(report.violations, [], "\(event)")
            seen.formUnion(report.leafTypes)
        }
        XCTAssertEqual(seen, allowedPayloadTypes)
    }

    /// The same rule read from the declaration, so it also holds for a case that `allCases` might forget.
    func testDeclaredPayloadTypesAreOnTheAllowList() throws {
        let source = try PackageFiles.file("Sources/Analytics/Events/AnalyticsEvent.swift")
        let cases = try DeclaredPayloads.cases(ofEnum: "AnalyticsEvent", in: source.contents)
        XCTAssertEqual(cases.map(\.name), AnalyticsEvent.Kind.allCases.map { "\($0)" }, "the source and Kind list the same cases")
        for declared in cases {
            for type in declared.payloadTypes {
                XCTAssertTrue(allowedPayloadTypes.contains(type), "case \(declared.name) declares a \(type) payload")
            }
        }
        XCTAssertEqual(Set(cases.flatMap(\.payloadTypes)), allowedPayloadTypes)
    }

    /// Independent of both lists above: text needs 16 bytes, a `Double`, an `Int`, a `Date` or a reference 8,
    /// a `Float` 4, a `UUID` 16. An event made only of small enums and Bools fits in less.
    func testAnEventIsTooSmallToHoldTextOrANumber() {
        XCTAssertLessThan(MemoryLayout<AnalyticsEvent>.size, 4)
        XCTAssertLessThan(MemoryLayout<AnalyticsEvent>.size, MemoryLayout<Float>.size)
        XCTAssertLessThan(MemoryLayout<AnalyticsEvent>.size, MemoryLayout<String>.size)
    }

    // MARK: The checks themselves are checked

    private enum Wrapped {
        case inner(CameraView)
    }

    private enum Leaky {
        case text(String)
        case substring(Substring)
        case number(Double)
        case labelled(seconds: Float)
        case count(Int)
        case identifier(UUID)
        case moment(Date)
        case optional(CameraView?)
        case list([CameraView])
        case nested(Wrapped)
        case pair(view: CameraView, note: String)
        case fine(CameraView)
        case flag(on: Bool)
        case both(view: CameraView, environment: CaptureEnvironment)
        case bare
    }

    func testTheInspectorFlagsEveryKindOfOpenPayload() {
        let leaks: [Leaky] = [
            .text("free text"), .substring("free text".prefix(4)), .number(172.5), .labelled(seconds: 12.4), .count(6),
            .identifier(UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()), .moment(Date(timeIntervalSince1970: 0)),
            .optional(.side), .optional(nil), .list([.side]), .nested(.inner(.side)), .pair(view: .side, note: "free text"),
        ]
        for leak in leaks {
            XCTAssertFalse(PayloadInspector.inspect(leak).violations.isEmpty, "\(leak) should be flagged")
        }
        XCTAssertTrue(PayloadInspector.inspect(Leaky.text("x")).violations.contains { $0.contains("text") })
        XCTAssertTrue(PayloadInspector.inspect(Leaky.number(1)).violations.contains { $0.contains("floating-point") })
        XCTAssertTrue(PayloadInspector.inspect(Leaky.labelled(seconds: 1)).violations.contains { $0.contains("floating-point") })
        XCTAssertTrue(PayloadInspector.inspect(Leaky.pair(view: .side, note: "x")).violations.contains { $0.contains("text") })

        XCTAssertEqual(PayloadInspector.inspect(Leaky.fine(.rear)), .init(leafTypes: ["CameraView"], violations: []))
        XCTAssertEqual(PayloadInspector.inspect(Leaky.flag(on: true)), .init(leafTypes: ["Bool"], violations: []))
        XCTAssertEqual(PayloadInspector.inspect(Leaky.both(view: .side, environment: .outdoor)),
                       .init(leafTypes: ["CameraView", "CaptureEnvironment"], violations: []))
        XCTAssertEqual(PayloadInspector.inspect(Leaky.bare), .init())
        XCTAssertFalse(PayloadInspector.inspect("not an enum").violations.isEmpty)
    }

    func testTheDeclarationReaderSeesEveryPayloadType() throws {
        let source = """
        public enum Sample: Sendable {
            /// A comment with case in it.
            case bare
            case one(CameraView)
            case labelled(detailed: Bool)
            case two(view: CameraView, note: String)
            case number(seconds: Double)
        }
        extension Sample {
            case ignored(Int)
        }
        """
        XCTAssertEqual(try DeclaredPayloads.cases(ofEnum: "Sample", in: source), [
            .init(name: "bare", payloadTypes: []),
            .init(name: "one", payloadTypes: ["CameraView"]),
            .init(name: "labelled", payloadTypes: ["Bool"]),
            .init(name: "two", payloadTypes: ["CameraView", "String"]),
            .init(name: "number", payloadTypes: ["Double"]),
        ])
        XCTAssertThrowsError(try DeclaredPayloads.cases(ofEnum: "Sample", in: "enum Sample {\n    case a, b\n}"))
        XCTAssertThrowsError(try DeclaredPayloads.cases(ofEnum: "Missing", in: source))
    }
}
