import Foundation
import WatchBridge
import XCTest

/// What decoding gave, as a value. The functions under test throw `WatchCodingError` and nothing else; that is
/// checked by the compiler here, because each `do` is declared to throw only that type.
enum Outcomes {
    static func decoding(data: Data) -> Result<WatchEnvelope, WatchCodingError> {
        do throws(WatchCodingError) {
            return .success(try WatchEnvelope.decode(data: data))
        } catch {
            return .failure(error)
        }
    }

    static func decoding(json: String) -> Result<WatchEnvelope, WatchCodingError> {
        decoding(data: Data(json.utf8))
    }

    static func decoding(propertyList dictionary: [String: Any]) -> Result<WatchEnvelope, WatchCodingError> {
        do throws(WatchCodingError) {
            return .success(try WatchEnvelope.decode(propertyList: dictionary))
        } catch {
            return .failure(error)
        }
    }

    static func encodingData(_ envelope: WatchEnvelope) -> Result<Data, WatchCodingError> {
        do throws(WatchCodingError) {
            return .success(try envelope.encodedData())
        } catch {
            return .failure(error)
        }
    }

    /// The error of a failed decode; fails the test and returns `nil` when decoding worked.
    static func failure(_ result: Result<WatchEnvelope, WatchCodingError>, _ note: String = "",
                        file: StaticString = #filePath, line: UInt = #line) -> WatchCodingError? {
        switch result {
        case .success(let envelope):
            XCTFail("decoded \(envelope) but should have been refused. \(note)", file: file, line: line)
            return nil
        case .failure(let error):
            return error
        }
    }
}

/// Asserts that a decode was refused with exactly `expected`.
func XCTAssertRefused(_ result: Result<WatchEnvelope, WatchCodingError>, _ expected: WatchCodingError, _ note: String = "",
                      file: StaticString = #filePath, line: UInt = #line) {
    guard let error = Outcomes.failure(result, note, file: file, line: line) else { return }
    XCTAssertEqual(error, expected, note, file: file, line: line)
}

/// Asserts that a decode gave exactly `expected`.
func XCTAssertDecoded(_ result: Result<WatchEnvelope, WatchCodingError>, _ expected: WatchEnvelope, _ note: String = "",
                      file: StaticString = #filePath, line: UInt = #line) {
    switch result {
    case .success(let envelope):
        XCTAssertEqual(envelope, expected, note, file: file, line: line)
    case .failure(let error):
        XCTFail("refused with \(error). \(note)", file: file, line: line)
    }
}
