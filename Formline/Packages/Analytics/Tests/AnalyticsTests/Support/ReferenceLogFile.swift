/// The documented rules of the log file, restated on a plain array of bytes with no file system:
///
/// - a record is one line, ended by a newline, added after everything already there;
/// - "a last line without a newline gets one before the next record is appended";
/// - "an append that takes it past the limit rewrites it ... with the newest lines that fit in half the limit",
///   and "the newest line is always kept";
/// - clearing removes the file.
///
/// Whatever else lands in the file from outside (text that is not a record, a cut, a removal) is applied to the
/// bytes as it is.
struct ReferenceLogFile {
    private static let newline: UInt8 = 0x0A

    let maximumBytes: Int
    /// `nil` while there is no file.
    private(set) var bytes: [UInt8]?
    /// How many appends led to a rewrite; lets a test prove that it went past the limit at all.
    private(set) var trimCount = 0

    init(maximumBytes: Int) {
        self.maximumBytes = maximumBytes
    }

    /// The lines that hold anything, oldest first.
    var lines: [[UInt8]] {
        (bytes ?? []).split(separator: Self.newline, omittingEmptySubsequences: true).map(Array.init)
    }

    // MARK: What the sink does

    mutating func append(line: String) {
        var next = bytes ?? []
        if let last = next.last, last != Self.newline {
            next.append(Self.newline)
        }
        next.append(contentsOf: Array(line.utf8))
        next.append(Self.newline)
        bytes = next
        if next.count > maximumBytes {
            trimCount += 1
            bytes = newestLines(fittingIn: maximumBytes / 2)
        }
    }

    mutating func clear() {
        bytes = nil
    }

    // MARK: What can happen from outside

    mutating func appendForeign(_ raw: [UInt8]) {
        bytes = (bytes ?? []) + raw
    }

    mutating func cutOff(last count: Int) {
        guard let current = bytes else { return }
        bytes = Array(current.dropLast(count))
    }

    private func newestLines(fittingIn budget: Int) -> [UInt8] {
        var kept: [[UInt8]] = []
        var size = 0
        for line in lines.reversed() {
            let cost = line.count + 1
            if !kept.isEmpty, size + cost > budget { break }
            kept.append(line)
            size += cost
        }
        var result: [UInt8] = []
        for line in kept.reversed() {
            result.append(contentsOf: line)
            result.append(Self.newline)
        }
        return result
    }
}
