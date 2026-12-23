// =============================================================================
// SYNWAVE - Strings.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The words of the application in eight languages, taken from the ones of the Android application.

import Foundation

public let languages = ["en", "es", "de", "fr", "it", "ja", "zh", "pt"]

/// The language to show, from the ones the phone prefers, in their order; English when none is one of the eight.
public func languageCode(_ preferred: [String]) -> String {
    for tag in preferred {
        let base = String(tag.prefix { $0 != "-" && $0 != "_" }).lowercased()
        if languages.contains(base) { return base }
    }
    return "en"
}

public struct Strings: Sendable {
    public let table: [String: String]

    public init(_ language: String) {
        table = Strings.load(language)
    }

    public static func load(_ language: String) -> [String: String] {
        guard let url = Bundle.module.url(forResource: language, withExtension: "json", subdirectory: "i18n"),
              let data = try? Data(contentsOf: url),
              let read = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return read
    }

    /// The words of a key; the key itself when there are none.
    public subscript(_ key: String) -> String { table[key] ?? key }

    /// The words with `{1}`, `{2}`... replaced, in one pass: a value is never taken for a placeholder.
    public func callAsFunction(_ key: String, _ values: String...) -> String {
        var out = ""
        var rest = Substring(self[key])
        while let open = rest.firstIndex(of: "{") {
            out += rest[..<open]
            let after = rest[rest.index(after: open)...]
            if let close = after.firstIndex(of: "}"), let number = Int(after[..<close]), values.indices.contains(number - 1) {
                out += values[number - 1]
                rest = after[after.index(after: close)...]
            } else {
                out += "{"
                rest = after
            }
        }
        return out + rest
    }
}
