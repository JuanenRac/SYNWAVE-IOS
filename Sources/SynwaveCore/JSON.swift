// =============================================================================
// SYNWAVE - JSON.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// A JSON value that keeps everything it was given, so that what is not touched goes back as it came. The readers are
// forgiving in the same way as the ones of the Android application: what is missing is empty, zero or false.

import Foundation

public enum JSON: Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])

    /// Null when the text is not JSON.
    public static func parse(_ text: String) -> JSON? {
        try? JSONDecoder().decode(JSON.self, from: Data(text.utf8))
    }

    public var encoded: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The member of an object; null when there is none.
    public subscript(_ name: String) -> JSON {
        if case .object(let members) = self { return members[name] ?? .null }
        return .null
    }

    public func has(_ name: String) -> Bool {
        if case .object(let members) = self { return members[name] != nil }
        return false
    }

    public var isNull: Bool { self == .null }
    public var object: [String: JSON]? { if case .object(let members) = self { return members } else { return nil } }
    public var array: [JSON] { if case .array(let items) = self { return items } else { return [] } }

    /// The value as a text; empty for null.
    public var text: String {
        switch self {
        case .null: return ""
        case .string(let value): return value
        case .bool(let value): return value ? "true" : "false"
        case .int(let value): return String(value)
        case .double(let value): return String(value)
        case .array, .object: return encoded
        }
    }

    public var textOrNil: String? { text.isEmpty ? nil : text }

    public var longOrNil: Int64? {
        switch self {
        case .int(let value): return value
        case .double(let value): return value.isFinite && abs(value) < 9e18 ? Int64(value) : nil
        case .string(let value): return Int64(value)
        default: return nil
        }
    }

    public var long: Int64 { longOrNil ?? 0 }
    public var integer: Int { Int(long) }

    public var flag: Bool {
        switch self {
        case .bool(let value): return value
        case .string(let value): return value.lowercased() == "true"
        default: return false
        }
    }

    public var strings: [String] { array.map(\.text) }

    /// The member put in place; a value that is not an object becomes one.
    public func setting(_ name: String, _ value: JSON) -> JSON {
        var members = object ?? [:]
        members[name] = value
        return .object(members)
    }
}

extension JSON: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSON].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSON].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}
