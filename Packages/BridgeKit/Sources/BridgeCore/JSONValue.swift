import Foundation

/// Any JSON document. ProPresenter's slide status differs between versions and between the
/// chunked stream and the plain endpoint, so it is read by path instead of a fixed model.
public enum JSONValue: Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public static func parse(_ data: Data) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: data)
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let object) = self { return object[key] }
        return nil
    }

    /// The value at a dotted path such as `["data", "current", "text"]`, or nil.
    public func value(at path: [String]) -> JSONValue? {
        var current: JSONValue? = self
        for key in path {
            current = current?[key]
        }
        return current
    }

    /// The string, when this is one.
    public var stringValue: String? {
        if case .string(let string) = self { return string }
        return nil
    }

    /// JavaScript truthiness, which the Electron version used to pick the first usable field:
    /// empty strings, zero, false and null are skipped; arrays and objects always count.
    public var isTruthy: Bool {
        switch self {
        case .string(let string): !string.isEmpty
        case .number(let number): number != 0 && !number.isNaN
        case .bool(let bool): bool
        case .array, .object: true
        case .null: false
        }
    }

    /// Text the way the slide text is shown: arrays are lines, numbers without a needless ".0".
    public var displayText: String {
        switch self {
        case .string(let string): string
        case .number(let number):
            number.rounded() == number && abs(number) < 1e15 ? String(Int64(number)) : String(number)
        case .bool(let bool): bool ? "true" : "false"
        case .array(let items): items.map(\.displayText).joined(separator: "\n")
        case .object: "[object Object]"
        case .null: ""
        }
    }
}

extension JSONValue: Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([JSONValue].self) {
            self = .array(array)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }
}
