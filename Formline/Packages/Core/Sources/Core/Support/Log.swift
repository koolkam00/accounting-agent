import Foundation
#if canImport(os)
import os
#endif

/// Local-only logging. Nothing here leaves the device.
public struct Log: Sendable {
    public let category: String
    #if canImport(os)
    private let logger: Logger
    #endif

    public init(category: String) {
        self.category = category
        #if canImport(os)
        logger = Logger(subsystem: "app.formline", category: category)
        #endif
    }

    public func debug(_ message: @autoclosure () -> String) {
        #if canImport(os)
        let text = message()
        logger.debug("\(text, privacy: .private)")
        #endif
    }

    public func info(_ message: @autoclosure () -> String) {
        #if canImport(os)
        let text = message()
        logger.info("\(text, privacy: .private)")
        #endif
    }

    public func error(_ message: @autoclosure () -> String) {
        let text = message()
        #if canImport(os)
        logger.error("\(text, privacy: .private)")
        #else
        FileHandle.standardError.write(Data("[\(category)] \(text)\n".utf8))
        #endif
    }
}
