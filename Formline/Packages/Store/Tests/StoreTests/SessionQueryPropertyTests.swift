import Core
import XCTest
@testable import Store

/// `SessionQuery` checked by stating what any correct answer must look like, for every combination of filters,
/// instead of comparing against hand-picked lists.
final class SessionQueryPropertyTests: XCTestCase {
    private let shoeA = Sample.uuid(2001)
    private let shoeB = Sample.uuid(2002)

    /// 72 sessions over every view, environment, shoe and archive state, with only three capture dates and two
    /// analysis dates so that ties are common.
    private func makeSessions() -> [StoredSession] {
        var sessions: [StoredSession] = []
        var number = 0
        for view in CameraView.allCases {
            for environment in CaptureEnvironment.allCases {
                for shoe in [nil, shoeA, shoeB] {
                    for archived in [false, true] {
                        for copy in 0..<3 {
                            number += 1
                            let capturedAt = Sample.date(Double((number * 7) % 3) * 100)
                            let createdAt = Sample.date(1000 + Double((number + copy) % 2) * 50)
                            sessions.append(Sample.session(number, capturedAt: capturedAt, createdAt: createdAt, view: view,
                                                           environment: environment, shoeID: shoe, isArchived: archived))
                        }
                    }
                }
            }
        }
        return sessions
    }

    private func queries() -> [SessionQuery] {
        var queries: [SessionQuery] = []
        let views: [CameraView?] = [nil] + CameraView.allCases.map { Optional($0) }
        let environments: [CaptureEnvironment?] = [nil] + CaptureEnvironment.allCases.map { Optional($0) }
        for view in views {
            for environment in environments {
                for shoe in [nil, shoeA, shoeB, Sample.uuid(2999)] {
                    for includeArchived in [false, true] {
                        for limit in [nil, 0, 1, 5, 1000] as [Int?] {
                            queries.append(SessionQuery(view: view, environment: environment, shoeID: shoe, includeArchived: includeArchived, limit: limit))
                        }
                    }
                }
            }
        }
        return queries
    }

    func testEveryQueryReturnsExactlyTheNewestMatchingSessionsInOrder() async throws {
        let sessions = makeSessions()
        XCTAssertEqual(sessions.count, 72)
        let repository = InMemorySessionRepository(sessions: sessions.reversed())
        let allQueries = queries()
        XCTAssertEqual(allQueries.count, 360)

        for query in allQueries {
            let result = await repository.sessions(matching: query)
            XCTAssertEqual(result, query.apply(to: sessions.shuffledDeterministically()), "the repository and the query agree, whatever the input order")

            // 1. Everything returned passes every filter.
            for session in result {
                if let view = query.view { XCTAssertEqual(session.analysis.capture.view, view) }
                if let environment = query.environment { XCTAssertEqual(session.analysis.capture.environment, environment) }
                if let shoe = query.shoeID { XCTAssertEqual(session.analysis.capture.shoeID, shoe) }
                if !query.includeArchived { XCTAssertFalse(session.isArchived) }
            }
            // 2. Nothing is returned twice.
            XCTAssertEqual(Set(result.map(\.id)).count, result.count)
            // 3. The count is the number of matching sessions, capped by the limit.
            let matching = sessions.filter { session in
                (query.view == nil || session.analysis.capture.view == query.view)
                    && (query.environment == nil || session.analysis.capture.environment == query.environment)
                    && (query.shoeID == nil || session.analysis.capture.shoeID == query.shoeID)
                    && (query.includeArchived || !session.isArchived)
            }
            XCTAssertEqual(result.count, min(matching.count, max(0, query.limit ?? Int.max)), "\(query)")
            // 4. Newest capture first; ties by newest analysis; then by id.
            for (earlier, later) in zip(result, result.dropFirst()) {
                let earlierKey = (earlier.analysis.capture.capturedAt, earlier.analysis.createdAt)
                let laterKey = (later.analysis.capture.capturedAt, later.analysis.createdAt)
                if earlierKey == laterKey {
                    XCTAssertLessThan(earlier.id.uuidString, later.id.uuidString)
                } else {
                    XCTAssertTrue(earlierKey > laterKey, "\(earlier.id) is listed before the newer \(later.id)")
                }
            }
            // 5. A limit keeps the newest: nothing left out is newer than the last one kept.
            if let last = result.last, result.count < matching.count {
                let kept = Set(result.map(\.id))
                for omitted in matching where !kept.contains(omitted.id) {
                    XCTAssertFalse(StoredSession.isOrderedNewestFirst(omitted, last), "\(omitted.id) is newer than a session that was kept")
                }
            }
        }
    }

    /// `history` hides archived sessions, `everything` hides nothing, and neither has a limit.
    func testTheTwoNamedQueries() {
        let sessions = makeSessions()
        XCTAssertEqual(SessionQuery.history.apply(to: sessions).count, 36)
        XCTAssertEqual(SessionQuery.everything.apply(to: sessions).count, 72)
        XCTAssertEqual(SessionQuery.history, SessionQuery())
        XCTAssertNil(SessionQuery.everything.limit)
    }
}

private extension Array {
    /// A fixed permutation (reverse, then interleave halves): different from the input order but the same on every run.
    func shuffledDeterministically() -> [Element] {
        let reversedCopy = Array(reversed())
        let half = reversedCopy.count / 2
        var result: [Element] = []
        for index in 0..<half {
            result.append(reversedCopy[half + index])
            result.append(reversedCopy[index])
        }
        result.append(contentsOf: reversedCopy[(2 * half)...])
        return result
    }
}
