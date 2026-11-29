import Core
import TestSupport
import XCTest
@testable import GaitKit

/// Event timing against SyntheticRunner ground truth over the grid
/// fps {60, 120, 240} × {treadmill, outdoor out-and-back} × 7 presets × foot keypoints {on, off}.
final class EventAccuracyTests: XCTestCase {
    func testPrintAccuracyTable() throws {
        for footKeypoints in [false, true] {
            let cells = try AccuracyGrid.cells(footKeypoints: footKeypoints)
            print(AccuracyGrid.table(cells, title: "GaitKit event timing vs synthetic ground truth"))
            print(AccuracyGrid.perPresetTable(cells, title: "per preset"))
        }
    }
}
