import Foundation

/// A JSON value with its own reader and its own writer. Nothing here uses the package's coding, so a test can
/// take a payload apart, change one thing, and put it together again by a second route.
indirect enum WireTree: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case list([WireTree])
    case object([String: WireTree])
}

extension WireTree: Decodable {
    /// Reads any JSON value. A boolean is tried before a number and a number before a string, and the decoder
    /// keeps the three apart, so `true`, `1` and `"1"` give three different trees.
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([WireTree].self) {
            self = .list(value)
        } else {
            self = .object(try container.decode([String: WireTree].self))
        }
    }

    static func parse(_ data: Data) throws -> WireTree {
        try JSONDecoder().decode(WireTree.self, from: data)
    }
}

// MARK: Writing

extension WireTree {
    /// JSON text written by hand. `keyOrder` decides the order of an object's keys (sorted when `nil`), and
    /// `spacing` is put around every separator, so the same tree can be written in many spellings.
    func text(keyOrder: (([String]) -> [String])? = nil, spacing: String = "") -> String {
        switch self {
        case .null:
            return "null"
        case .bool(let value):
            return value ? "true" : "false"
        case .number(let value):
            // A whole number is written without a fraction; anything else with enough digits to read back exactly.
            if value == value.rounded(), abs(value) < 9_007_199_254_740_992 { return String(Int64(value)) }
            return "\(value)"
        case .string(let value):
            return Self.quoted(value)
        case .list(let elements):
            let parts = elements.map { $0.text(keyOrder: keyOrder, spacing: spacing) }
            return "[" + spacing + parts.joined(separator: spacing + "," + spacing) + spacing + "]"
        case .object(let members):
            let keys = keyOrder?(members.keys.sorted()) ?? members.keys.sorted()
            let parts: [String] = keys.compactMap { key in
                guard let value = members[key] else { return nil }
                return Self.quoted(key) + spacing + ":" + spacing + value.text(keyOrder: keyOrder, spacing: spacing)
            }
            return "{" + spacing + parts.joined(separator: spacing + "," + spacing) + spacing + "}"
        }
    }

    var data: Data { Data(text().utf8) }

    private static func quoted(_ string: String) -> String {
        var result = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default:
                if scalar.value < 0x20 {
                    let hex = String(scalar.value, radix: 16)
                    result += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result + "\""
    }

    /// The tree as a dictionary of plain Swift values, the way a caller would build one by hand: whole
    /// numbers as `Int`, the rest as `Double`. `nil` when the tree is not an object or holds a null, which a
    /// property list cannot.
    var propertyList: [String: Any]? {
        guard case .object = self else { return nil }
        return propertyListValue as? [String: Any]
    }

    private var propertyListValue: Any? {
        switch self {
        case .null:
            return nil
        case .bool(let value):
            return value
        case .number(let value):
            if value == value.rounded(), abs(value) < 9_007_199_254_740_992 { return Int(value) }
            return value
        case .string(let value):
            return value
        case .list(let elements):
            var values: [Any] = []
            for element in elements {
                guard let value = element.propertyListValue else { return nil }
                values.append(value)
            }
            return values
        case .object(let members):
            var values: [String: Any] = [:]
            for (key, member) in members {
                guard let value = member.propertyListValue else { return nil }
                values[key] = value
            }
            return values
        }
    }
}

// MARK: Taking apart and changing

extension WireTree {
    /// Every node below this one with its path of keys. A list is one node: its elements are not visited.
    var nodes: [(path: [String], value: WireTree)] {
        var found: [(path: [String], value: WireTree)] = []
        func visit(_ tree: WireTree, _ path: [String]) {
            guard case .object(let members) = tree else { return }
            for key in members.keys.sorted() {
                guard let member = members[key] else { continue }
                found.append((path + [key], member))
                visit(member, path + [key])
            }
        }
        visit(self, [])
        return found
    }

    /// Paths of every object in the tree, the root (an empty path) included.
    var objectPaths: [[String]] {
        var paths: [[String]] = []
        if case .object = self { paths.append([]) }
        for node in nodes {
            if case .object = node.value { paths.append(node.path) }
        }
        return paths
    }

    func value(at path: [String]) -> WireTree? {
        guard let key = path.first else { return self }
        guard case .object(let members) = self, let member = members[key] else { return nil }
        return member.value(at: Array(path.dropFirst()))
    }

    /// The tree with the value at `path` replaced, added when the last key is new, or removed for `nil`.
    func setting(_ replacement: WireTree?, at path: [String]) -> WireTree {
        guard let key = path.first else { return replacement ?? self }
        guard case .object(var members) = self else { return self }
        if path.count == 1 {
            members[key] = replacement
        } else if let member = members[key] {
            members[key] = member.setting(replacement, at: Array(path.dropFirst()))
        }
        return .object(members)
    }

    /// One word for the JSON type, to pick a replacement of another type.
    var typeName: String {
        switch self {
        case .null: "null"
        case .bool: "bool"
        case .number: "number"
        case .string: "string"
        case .list: "list"
        case .object: "object"
        }
    }
}
