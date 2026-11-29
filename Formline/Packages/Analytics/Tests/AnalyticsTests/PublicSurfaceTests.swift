import Analytics
import Core
import XCTest

/// What the package shows to the rest of the app, read from its source text and checked by the compiler.
final class PublicSurfaceTests: XCTestCase {
    private func requireSendable<Value: Sendable>(_: Value.Type) {}

    /// Contract A.5: "Value types + `Sendable` by default." This compiles only while every public type can
    /// cross from one concurrency domain to another.
    func testEveryPublicTypeIsSendable() async {
        requireSendable(AnalyticsEvent.self)
        requireSendable(AnalyticsEvent.Kind.self)
        requireSendable(AnalysisDurationBucket.self)
        requireSendable(AnalyticsPaywallTrigger.self)
        requireSendable(AnalyticsRecord.self)
        requireSendable(AnalyticsStoredLog.self)
        requireSendable(AnalyticsLogError.self)
        requireSendable(NoOpAnalyticsSink.self)
        requireSendable(LocalAnalyticsSink.self)
        requireSendable((any AnalyticsSink).self)

        // A sink made in one place and used from a task elsewhere.
        let local = LocalAnalyticsSink(capacity: 4, clock: Fixture.clock())
        let sink: any AnalyticsSink = local
        await Task.detached { sink.record(.appOpened) }.value
        await MainActor.run { sink.record(.resultViewed(detailed: true)) }
        XCTAssertEqual(local.recentRecords().map(\.event), [.appOpened, .resultViewed(detailed: true)])
    }

    /// Top-level public types, read from the sources. Contract A.9: "No type may share its module's name."
    /// Contract B6: a public name that another package also declares "compiles alone and breaks the app, which
    /// imports both"; so every public type here carries the package's name in its own, or is on the short
    /// list below, and a new public type has to be added to this test on purpose.
    func testPublicTypeNamesArePinnedAndCarryThePackagesName() throws {
        let declaration = #/^public\s+(?:final\s+)?(?:struct|enum|class|protocol|actor)\s+([A-Za-z_][A-Za-z0-9_]*)/#
        var names: [String] = []
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            for line in file.contents.components(separatedBy: "\n") {
                if let match = line.firstMatch(of: declaration) { names.append(String(match.1)) }
            }
        }
        XCTAssertEqual(names.sorted(), [
            "AnalysisDurationBucket", "AnalyticsEvent", "AnalyticsLogError", "AnalyticsPaywallTrigger", "AnalyticsRecord",
            "AnalyticsSink", "AnalyticsStoredLog", "LocalAnalyticsSink", "NoOpAnalyticsSink",
        ])
        XCTAssertFalse(names.contains("Analytics"))
        for name in names where name != "AnalysisDurationBucket" {
            XCTAssertTrue(name.contains("Analytics"), "\(name) could meet a type of the same name in another package")
        }
    }

    /// Contract A.10: "Public API has doc comments." Every `public` declaration, and every case of the public
    /// enums that are the vocabulary, has a `///` comment directly above it.
    func testEveryPublicDeclarationHasADocComment() throws {
        // The files that declare the vocabulary: the events, their two payload enums, and the log's error.
        // (`AnalyticsEvent.Kind` repeats the events' cases one for one and points to their comments.)
        let vocabularyFiles = [
            "Events/AnalyticsEvent.swift", "Events/AnalysisDurationBucket.swift", "Events/AnalyticsPaywallTrigger.swift",
            "Local/AnalyticsLogError.swift",
        ]
        var publicDeclarations = 0
        var cases = 0
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            let documentsItsCases = vocabularyFiles.contains { file.path == "Sources/Analytics/\($0)" }
            var previous = ""
            for line in file.contents.components(separatedBy: "\n") {
                let text = line.trimmingCharacters(in: .whitespaces)
                if text.isEmpty { continue }
                if text.hasPrefix("public ") {
                    publicDeclarations += 1
                    XCTAssertTrue(previous.hasPrefix("///"), "\(file.path): no doc comment above `\(text)`")
                }
                if documentsItsCases, text.firstMatch(of: #/^case\s+[a-z][A-Za-z0-9]*(\(| =|$)/#) != nil {
                    cases += 1
                    XCTAssertTrue(previous.hasPrefix("///"), "\(file.path): no doc comment above `\(text)`")
                }
                // An attribute line between the comment and the declaration does not break the pair.
                if !text.hasPrefix("@") { previous = text }
            }
        }
        XCTAssertGreaterThanOrEqual(publicDeclarations, 40, "the scan read the declarations")
        XCTAssertEqual(cases, 18 + AnalysisDurationBucket.allCases.count + AnalyticsPaywallTrigger.allCases.count + 1,
                       "the cases of AnalyticsEvent, of the two payload enums and of AnalyticsLogError")
    }

    /// Contract C3: "no identifiers". Nothing in the sources reaches for anything that names this device, this
    /// install or this person, or that could mint a random identifier. Nothing writes to the console or the
    /// system log, and the only time a record ever gets is the injected clock's.
    func testSourcesNeverReachForAnythingThatIdentifiesTheDeviceOrThePerson() throws {
        let banned = [
            "UUID", "ProcessInfo", "hostName", "NSUserName", "NSFullUserName", "UserDefaults", "NSHomeDirectory", "Bundle",
            "Locale", "TimeZone", "identifierFor", "advertising", "Keychain", "SecItem", "getenv", "random", "arc4",
            "ObjectIdentifier", "unsafeBitCast", "hashValue", "Pasteboard",
        ]
        let sources = try PackageFiles.swiftFiles(under: "Sources")
        XCTAssertGreaterThanOrEqual(sources.count, 14)
        for file in sources {
            let code = file.codeLines.joined(separator: "\n")
            for symbol in banned {
                XCTAssertNil(code.range(of: symbol, options: .caseInsensitive), "\(file.path) uses \(symbol)")
            }
        }
        XCTAssertNotNil("let id = UUID()".range(of: banned[0], options: .caseInsensitive), "the scan finds what it looks for")

        // Events go to the ring and the log file and nowhere else on the device either: not to the console and
        // not to the system log, which can leave the device inside a diagnostics report.
        let outputChannels = [
            #"\bprint\("#, #"\bdebugPrint\("#, #"\bdump\("#, #"NSLog"#, #"os_log"#, #"\bLogger\b"#, #"OSLog"#,
            #"standardOutput"#, #"standardError"#, #"\bLog\("#,   // the last one is Core's own logger
        ]
        for file in sources {
            let code = file.codeLines.joined(separator: "\n")
            for channel in outputChannels {
                XCTAssertNil(code.range(of: channel, options: .regularExpression), "\(file.path) writes to \(channel)")
            }
        }
        XCTAssertNotNil("    Log(category: \"x\").error(name)".range(of: outputChannels[9], options: .regularExpression))
        XCTAssertNil("AnalyticsStoredLog(records: [])".range(of: outputChannels[9], options: .regularExpression))

        // The only clock a record ever sees is the injected one.
        let sink = try PackageFiles.file("Sources/Analytics/Sinks/LocalAnalyticsSink.swift")
        XCTAssertEqual(sink.codeLines.joined(separator: "\n").matches(of: #/clock\.now\(\)/#).count, 1)
        for file in sources where !file.path.hasSuffix("AnalyticsRecord.swift") {
            let code = file.codeLines.joined(separator: "\n")
            XCTAssertNil(code.range(of: "Date("), "\(file.path) makes a date of its own")
        }
    }
}
