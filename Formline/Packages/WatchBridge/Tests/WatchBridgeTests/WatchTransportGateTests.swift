import Core
import Foundation
import WatchBridge
import XCTest

/// Spec §2.3: the watchOS app is [v1.1]. Contract A.14: v1.1 items are "always behind their FeatureFlag (off by
/// default)". The Watch link's flag is `watchCompanion`.
final class WatchTransportGateTests: XCTestCase {
    /// Contract C5: "flags default off for every post-MVP item".
    func testTheWatchFlagIsAPostMVPFlagThatIsOffByDefault() {
        XCTAssertEqual(FeatureFlag.watchCompanion.release, .v1_1)
        XCTAssertFalse(FeatureFlag.watchCompanion.defaultValue)
        XCTAssertFalse(FeatureFlags.defaults.isEnabled(.watchCompanion))
        XCTAssertFalse(WatchTransportGate.isLinkAllowed(flags: .defaults))
    }

    func testWithDefaultFlagsTheTransportIsTheUnavailableOne() async {
        let pair = LoopbackWatchTransport.makePair()
        let transport = WatchTransportGate.transport(flags: .defaults, whenAllowed: pair.phone)
        XCTAssertTrue(transport is UnavailableWatchTransport)
        XCTAssertFalse(transport.isReachable)
        let refused = await transportError { try await transport.send(Fixtures.envelope(.checkpoint(.armed))) }
        XCTAssertEqual(refused, .unavailable)

        // Nothing reached the pair that was offered.
        pair.phone.close()
        let atWatch = await StreamReading.drain(pair.watch.incoming)
        XCTAssertEqual(atWatch, [])
    }

    /// "`candidate` is not even created while the flag is off."
    func testTheOfferedTransportIsNotCreatedWhileTheFlagIsOff() {
        var created = 0
        func makeTransport() -> any WatchTransport {
            created += 1
            return LoopbackWatchTransport.makePair().phone
        }
        _ = WatchTransportGate.transport(flags: .defaults, whenAllowed: makeTransport())
        XCTAssertEqual(created, 0)
        _ = WatchTransportGate.transport(flags: FeatureFlags(overrides: [.watchCompanion: false]), whenAllowed: makeTransport())
        XCTAssertEqual(created, 0)
        _ = WatchTransportGate.transport(flags: FeatureFlags(overrides: [.watchCompanion: true]), whenAllowed: makeTransport())
        XCTAssertEqual(created, 1)
    }

    func testWithTheFlagOnTheOfferedTransportIsUsed() async throws {
        let flags = FeatureFlags.defaults.setting(.watchCompanion, to: true)
        XCTAssertTrue(WatchTransportGate.isLinkAllowed(flags: flags))
        let pair = LoopbackWatchTransport.makePair()
        let transport = WatchTransportGate.transport(flags: flags, whenAllowed: pair.phone)
        XCTAssertTrue(transport is LoopbackWatchTransport)
        XCTAssertTrue(transport.isReachable)
        try await transport.send(Fixtures.envelope(.checkpoint(.armed), number: 7))
        pair.phone.close()
        let atWatch = await StreamReading.drain(pair.watch.incoming)
        XCTAssertEqual(atWatch.map(\.id), [Fixtures.uuid(7)])
    }

    /// No other flag opens the link, alone or all together.
    func testOnlyTheWatchFlagOpensTheLink() {
        for flag in FeatureFlag.allCases where flag != .watchCompanion {
            let flags = FeatureFlags(overrides: [flag: true])
            XCTAssertFalse(WatchTransportGate.isLinkAllowed(flags: flags), flag.rawValue)
            XCTAssertTrue(WatchTransportGate.transport(flags: flags, whenAllowed: LoopbackWatchTransport.makePair().phone) is UnavailableWatchTransport,
                          flag.rawValue)
        }
        var everythingElse: [FeatureFlag: Bool] = [:]
        for flag in FeatureFlag.allCases { everythingElse[flag] = flag != .watchCompanion }
        XCTAssertFalse(WatchTransportGate.isLinkAllowed(flags: FeatureFlags(overrides: everythingElse)))

        var onlyWatch: [FeatureFlag: Bool] = [:]
        for flag in FeatureFlag.allCases { onlyWatch[flag] = flag == .watchCompanion }
        XCTAssertTrue(WatchTransportGate.isLinkAllowed(flags: FeatureFlags(overrides: onlyWatch)))
    }
}
