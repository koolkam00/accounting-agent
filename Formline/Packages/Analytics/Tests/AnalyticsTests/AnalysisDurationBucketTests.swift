import Analytics
import XCTest

final class AnalysisDurationBucketTests: XCTestCase {
    /// "Each bucket includes its lower bound and excludes its upper bound."
    func testBucketBoundaries() {
        let expectations: [(seconds: Double, bucket: AnalysisDurationBucket)] = [
            (0, .under5Seconds), (0.001, .under5Seconds), (4.999, .under5Seconds),
            (5, .from5To15Seconds), (14.999, .from5To15Seconds),
            (15, .from15To30Seconds), (29.999, .from15To30Seconds),
            (30, .from30To60Seconds), (59.999, .from30To60Seconds),
            (60, .from60To120Seconds), (119.999, .from60To120Seconds),
            (120, .from120Seconds), (3600, .from120Seconds), (1e12, .from120Seconds),
        ]
        for (seconds, bucket) in expectations {
            XCTAssertEqual(AnalysisDurationBucket(seconds: seconds), bucket, "\(seconds) s")
        }
    }

    /// "Times below zero count as the shortest bucket; a time that is not a number counts as the longest."
    func testOddInputsLandInADefinedBucket() {
        XCTAssertEqual(AnalysisDurationBucket(seconds: -1), .under5Seconds)
        XCTAssertEqual(AnalysisDurationBucket(seconds: -.infinity), .under5Seconds)
        XCTAssertEqual(AnalysisDurationBucket(seconds: .infinity), .from120Seconds)
        XCTAssertEqual(AnalysisDurationBucket(seconds: .nan), .from120Seconds)
    }

    func testDurationInitialiserUsesTheSameBoundaries() {
        XCTAssertEqual(AnalysisDurationBucket(duration: .zero), .under5Seconds)
        XCTAssertEqual(AnalysisDurationBucket(duration: .milliseconds(4_999)), .under5Seconds)
        XCTAssertEqual(AnalysisDurationBucket(duration: .milliseconds(5_000)), .from5To15Seconds)
        XCTAssertEqual(AnalysisDurationBucket(duration: .seconds(29) + .milliseconds(999)), .from15To30Seconds)
        XCTAssertEqual(AnalysisDurationBucket(duration: .seconds(30)), .from30To60Seconds)
        XCTAssertEqual(AnalysisDurationBucket(duration: .seconds(119) + .milliseconds(999)), .from60To120Seconds)
        XCTAssertEqual(AnalysisDurationBucket(duration: .seconds(120)), .from120Seconds)
        XCTAssertEqual(AnalysisDurationBucket(duration: .seconds(-3)), .under5Seconds)
    }

    func testBucketsAreInAscendingOrderAndCoverEveryDuration() {
        // Sweep 0…200 s in 0.25 s steps: the bucket index never goes down and every bucket is hit.
        let order = AnalysisDurationBucket.allCases
        var last = 0
        var seen = Set<AnalysisDurationBucket>()
        for step in 0...800 {
            let bucket = AnalysisDurationBucket(seconds: Double(step) * 0.25)
            let index = order.firstIndex(of: bucket) ?? -1
            XCTAssertGreaterThanOrEqual(index, last)
            last = index
            seen.insert(bucket)
        }
        XCTAssertEqual(seen, Set(order))
    }
}
